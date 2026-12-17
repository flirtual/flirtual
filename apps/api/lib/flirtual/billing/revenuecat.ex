defmodule Flirtual.Billing.RevenueCat do
  @moduledoc """
  RevenueCat, which reports App Store and Play Store purchases: what a customer holds there, and
  the customer record itself. Only `Flirtual.Billing` calls it, never inside a transaction.
  """
  use Flirtual.Logger, :revenuecat

  alias Flirtual.Billing.{Errors, Plan}
  alias Flirtual.Data

  defp config(key), do: Application.get_env(:flirtual, __MODULE__, [])[key]

  def configured?, do: not is_nil(config(:api_key))

  @doc "The stores it reports for: none, unless it is configured."
  def stores, do: if(configured?(), do: [:app_store, :play_store], else: [])

  def customer_url(revenuecat_id),
    do:
      "https://app.revenuecat.com/projects/#{config(:project_id)}/customers/" <>
        URI.encode(revenuecat_id, &URI.char_unreserved?/1)

  defp fetch(method, pathname) do
    url = "https://api.revenuecat.com/v1/" <> pathname
    log(:debug, [method, url], nil)

    [
      method: method,
      url: url,
      headers: [{"authorization", "Bearer " <> config(:api_key)}],
      decode_body: false,
      retry: false,
      finch: [name: Flirtual.Finch]
    ]
    |> Keyword.merge(Application.get_env(:flirtual, :billing_req_options, []))
    |> Req.request()
  end

  def anonymous_id?(app_user_id) when is_binary(app_user_id),
    do: String.starts_with?(app_user_id, "$RCAnonymousID:")

  def anonymous_id?(_), do: false

  @doc """
  The customer an anonymous RevenueCat id was merged into, once our SDK has claimed it: the id
  we gave them, or `nil`.
  """
  def original_id(app_user_id) do
    with {:ok, %{"original_app_user_id" => original_id}} when is_binary(original_id) <-
           subscriber(app_user_id),
         false <- anonymous_id?(original_id) do
      original_id
    else
      _ -> nil
    end
  end

  # Fetching a subscriber upserts it: an id RevenueCat has never seen returns 201 with no
  # entitlements.
  defp subscriber(nil), do: {:ok, nil}

  defp subscriber(revenuecat_id) when is_binary(revenuecat_id) do
    case fetch(:get, "subscribers/#{URI.encode_www_form(revenuecat_id)}") do
      {:ok, %Req.Response{status: status, body: body}} when status in 200..299 ->
        case Jason.decode(body) do
          {:ok, %{"subscriber" => subscriber}} -> {:ok, subscriber}
          _ -> unavailable(:malformed)
        end

      {:ok, %Req.Response{status: 404}} ->
        {:ok, nil}

      {:ok, %Req.Response{status: 429} = response} ->
        {:error,
         Errors.ProviderUnavailable.rate_limited(
           :revenuecat,
           response |> Req.Response.get_header("retry-after") |> List.first()
         )}

      {:ok, %Req.Response{status: status}} ->
        unavailable(status)

      {:error, reason} ->
        unavailable(reason)
    end
  end

  defp unavailable(reason),
    do: {:error, Errors.ProviderUnavailable.exception(provider: :revenuecat, reason: reason)}

  @doc "Whether RevenueCat reports Premium for the customer yet."
  def premium?(revenuecat_id) do
    with {:ok, subscriber} <- subscriber(revenuecat_id) do
      {:ok, entitles_now?(premium_entitlement(subscriber))}
    end
  end

  @doc """
  An anonymous customer RevenueCat opened for a Play purchase it learned about from Google
  before our SDK reported it, which still holds Premium: the purchase hasn't been claimed.
  """
  def unclaimed?(app_user_id) do
    with true <- anonymous_id?(app_user_id),
         {:ok, subscriber} <- subscriber(app_user_id) do
      entitles_now?(premium_entitlement(subscriber))
    else
      _ -> false
    end
  end

  @doc """
  What the customer holds, as reconcile rows, one per store and kind. A store enforces a single
  live subscription per customer, but two products can briefly overlap (Apple keeps an
  introductory offer active beside the product it was upgraded to), so the longest-lived one per
  store wins.
  """
  def rows(revenuecat_id) do
    with [_ | _] <- stores(),
         {:ok, subscriber} <- subscriber(revenuecat_id) do
      {:ok, subscription_rows(subscriber) ++ one_time_rows(subscriber)}
    else
      [] -> {:ok, []}
      error -> error
    end
  end

  defp subscription_rows(nil), do: []

  defp subscription_rows(subscriber) do
    (subscriber["subscriptions"] || %{})
    |> Enum.flat_map(fn {product, subscription} ->
      with store when not is_nil(store) <- store(subscription["store"]),
           %Data.Plan{} = plan <- subscription_plan(store, product, subscription),
           {:ok, entitled_until} <- subscription_until(subscription) do
        [
          %{
            kind: :subscription,
            store: store,
            plan_id: plan.id,
            entitled_until: entitled_until,
            renews: renewing?(subscription),
            renewal_pending: renewal_pending?(subscription),
            store_id: store_id(subscription)
          }
        ]
      else
        _ ->
          log(:warning, [:rows], "skipping unrecognized subscription: #{product}")
          []
      end
    end)
    |> Enum.group_by(& &1.store)
    |> Enum.map(fn {_store, rows} -> Enum.max_by(rows, &DateTime.to_unix(&1.entitled_until)) end)
  end

  # A refunded purchase disappears from non_subscriptions, so presence means owned.
  defp one_time_rows(nil), do: []

  defp one_time_rows(subscriber) do
    (subscriber["non_subscriptions"] || %{})
    |> Enum.flat_map(fn {product, purchases} ->
      with %{} = purchase <- List.last(purchases || []),
           store when not is_nil(store) <- store(purchase["store"]),
           %Data.Plan{} = plan <- Plan.by_store_product(store, product) do
        [
          %{
            kind: :one_time,
            store: store,
            plan_id: plan.id,
            entitled_until: nil,
            renews: nil,
            renewal_pending: nil,
            store_id: store_id(purchase)
          }
        ]
      else
        _ ->
          log(:warning, [:rows], "skipping unrecognized purchase: #{product}")
          []
      end
    end)
    |> Enum.uniq_by(& &1.store)
  end

  defp store("app_store"), do: :app_store
  defp store("mac_app_store"), do: :app_store
  defp store("play_store"), do: :play_store
  defp store(_), do: nil

  # RevenueCat splits a Play product into the product and its base plan; joined, they are the
  # id stored on the plan. Apple products carry the whole id in the product identifier.
  defp subscription_plan(store, product, subscription) do
    case subscription["product_plan_identifier"] do
      nil -> Plan.by_store_product(store, product)
      base_plan -> Plan.by_store_product(store, "#{product}:#{base_plan}")
    end
  end

  # RevenueCat suffixes renewals with "..N"; the base is the Apple original transaction id or
  # the Play order id.
  defp store_id(purchase) do
    case purchase["store_transaction_id"] do
      nil -> nil
      id -> id |> String.split("..") |> List.first()
    end
  end

  defp subscription_until(subscription) do
    with {:ok, expires_at} <- parse_datetime(subscription["expires_date"]) do
      {:ok,
       expires_at
       |> grace_period(subscription["grace_period_expires_date"])
       |> settling(subscription)}
    end
  end

  # A missing expires_date is a lifetime purchase. A billing grace period keeps the user
  # entitled: the store is still retrying their payment.
  defp premium_entitlement(%{"entitlements" => %{"premium" => premium}} = subscriber) do
    case premium["expires_date"] do
      nil ->
        :perpetual

      expires_date ->
        case parse_datetime(expires_date) do
          {:ok, expires_at} ->
            subscription =
              get_in(subscriber, ["subscriptions", premium["product_identifier"]]) || %{}

            {:until,
             expires_at
             |> grace_period(premium["grace_period_expires_date"])
             |> settling(subscription)}

          :error ->
            :none
        end
    end
  end

  defp premium_entitlement(_), do: :none

  defp entitles_now?(:perpetual), do: true
  defp entitles_now?({:until, until}), do: DateTime.after?(until, DateTime.utc_now())
  defp entitles_now?(:none), do: false

  defp grace_period(expires_at, grace_period_expires_date) do
    case parse_datetime(grace_period_expires_date) do
      {:ok, grace_at} -> Enum.max([expires_at, grace_at], DateTime)
      :error -> expires_at
    end
  end

  # How long to wait for a pending renewal to settle.
  @settling_days 3

  # A renewal Google hasn't settled leaves the term ended with none of its other signals set: it
  # has neither taken the money nor given up on it. Once it gives up, billing_issues_detected_at
  # lands within about a day and this stops applying. Anchored to the term end rather than now,
  # so reconciling repeatedly can't walk it forward.
  defp settling(until, subscription) do
    if DateTime.after?(until, DateTime.utc_now()) or not quiet?(subscription),
      do: until,
      else: DateTime.add(until, @settling_days, :day)
  end

  # The store still intends to renew it: nobody has unsubscribed and nothing was refunded. A
  # billing issue doesn't clear this; the store is retrying.
  defp renewing?(%{"unsubscribe_detected_at" => nil, "refunded_at" => nil}), do: true
  defp renewing?(_), do: false

  # Apple and Google give up retrying a payment within 60 days.
  @pending_days 60

  # It means to renew but the money hasn't arrived: the store has raised a billing issue and is
  # retrying, or the term ended with no signal either way.
  defp renewal_pending?(subscription) do
    case parse_datetime(subscription["expires_date"]) do
      {:ok, expires_at} ->
        now = DateTime.utc_now()

        renewing?(subscription) and
          (not is_nil(subscription["billing_issues_detected_at"]) or
             not DateTime.after?(expires_at, now)) and
          DateTime.after?(DateTime.add(expires_at, @pending_days, :day), now)

      :error ->
        false
    end
  end

  # No signals at all: settling only applies while the store hasn't told us anything, since a
  # raised billing issue comes with its own grace.
  defp quiet?(%{
         "unsubscribe_detected_at" => nil,
         "billing_issues_detected_at" => nil,
         "refunded_at" => nil
       }),
       do: true

  defp quiet?(_), do: false

  defp parse_datetime(nil), do: :error

  defp parse_datetime(value) do
    case DateTime.from_iso8601(value) do
      {:ok, value, _} -> {:ok, value}
      _ -> :error
    end
  end

  @doc """
  Cancels the customer's Play subscriptions that are still charging, which would otherwise keep
  charging a deleted account: `:ok`, or the first error. Apple doesn't let us cancel theirs.
  """
  def cancel_subscriptions(nil), do: :ok

  def cancel_subscriptions(revenuecat_id) do
    case subscriber(revenuecat_id) do
      {:ok, subscriber} ->
        subscriber
        |> cancellable_transactions()
        |> Enum.map(&cancel_subscription(revenuecat_id, &1))
        |> Enum.find(:ok, &(&1 != :ok))

      {:error, reason} = error ->
        log(:error, [:cancel_subscriptions, revenuecat_id], reason)
        error
    end
  end

  defp cancellable_transactions(%{"subscriptions" => subscriptions})
       when is_map(subscriptions) do
    subscriptions
    |> Map.values()
    |> Enum.filter(
      &(&1["store"] == "play_store" and renewing?(&1) and
          (not lapsed?(&1) or renewal_pending?(&1)))
    )
    |> Enum.map(& &1["store_transaction_id"])
    |> Enum.reject(&is_nil/1)
  end

  defp cancellable_transactions(_), do: []

  defp cancel_subscription(revenuecat_id, store_transaction_id) do
    path =
      "subscribers/#{URI.encode_www_form(revenuecat_id)}/subscriptions/" <>
        "#{URI.encode_www_form(store_transaction_id)}/cancel"

    case fetch(:post, path) do
      {:ok, %Req.Response{status: status}} when status in 200..299 ->
        :ok

      {:ok, %Req.Response{status: status}} = other ->
        log(:error, [:cancel_subscription, store_transaction_id], other)
        unavailable(status)

      {:error, reason} ->
        log(:error, [:cancel_subscription, store_transaction_id], reason)
        unavailable(reason)
    end
  end

  defp lapsed?(subscription) do
    case parse_datetime(subscription["expires_date"]) do
      {:ok, expires_at} -> not DateTime.after?(expires_at, DateTime.utc_now())
      :error -> false
    end
  end

  @doc "Deletes the RevenueCat customer, if there is one."
  def delete_customer(nil), do: :ok

  def delete_customer(revenuecat_id) do
    case fetch(:delete, "subscribers/#{URI.encode_www_form(revenuecat_id)}") do
      {:ok, %Req.Response{status: status}} when status in [200, 404] ->
        :ok

      reason ->
        log(:error, [:delete_customer, revenuecat_id], reason)

        Sentry.capture_message("RevenueCat customer deletion failed",
          level: :error,
          extra: %{revenuecat_customer: revenuecat_id, reason: inspect(reason)}
        )

        {:error, reason}
    end
  end
end
