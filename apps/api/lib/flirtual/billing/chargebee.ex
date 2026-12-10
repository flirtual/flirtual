defmodule Flirtual.Billing.Chargebee do
  @moduledoc """
  Chargebee, the web store: what a customer holds there, its hosted checkout and portal, and the
  customer record itself. Only `Flirtual.Billing` calls it, never inside a transaction.
  """
  use Flirtual.Logger, :chargebee

  alias Flirtual.Billing.{Customer, Errors, Plan}
  alias Flirtual.Data

  # The statuses in which Chargebee still grants the customer access.
  @active_statuses ["active", "non_renewing"]

  @doc "The stores it reports for: none, unless it is configured."
  def stores, do: if(Application.get_env(:chargebeex, :namespace), do: [:chargebee], else: [])

  @doc """
  What the customer holds here, as reconcile rows, one per kind. Our checkout reuses a
  customer's existing subscription (replace_item_list), so a customer has at most one live
  subscription; if several ever appear, the longest-lived wins. A lifetime is keyed on its
  transaction, `lifetime_transaction_id`, rather than the customer, and only a refund or failed
  payment revokes it.
  """
  def rows(chargebee_id, lifetime) do
    with [_ | _] <- stores(),
         {:ok, subscriptions} <- subscription_rows(chargebee_id),
         {:ok, one_times} <- one_time_rows(lifetime) do
      {:ok, subscriptions ++ one_times}
    else
      [] -> {:ok, []}
      error -> error
    end
  end

  defp subscription_rows(nil), do: {:ok, []}

  defp subscription_rows(customer_id) do
    case Chargebeex.Subscription.list(%{"customer_id[is]" => customer_id}) do
      {:ok, subscriptions, _} ->
        subscriptions
        |> Enum.filter(&(&1.status in @active_statuses))
        |> Enum.sort_by(&(&1.current_term_end || 0), :desc)
        |> Enum.take(1)
        |> Enum.flat_map(&subscription_row/1)
        |> then(&{:ok, &1})

      error ->
        failure(:subscription_rows, customer_id, error)
    end
  end

  defp subscription_row(subscription) do
    case subscription_plan(subscription) do
      %Data.Plan{} = plan ->
        [
          %{
            kind: :subscription,
            store: :chargebee,
            plan_id: plan.id,
            entitled_until:
              subscription.current_term_end &&
                DateTime.from_unix!(subscription.current_term_end),
            renews: subscription.status == "active",
            renewal_pending: false,
            store_id: subscription.id
          }
        ]

      nil ->
        log(:warning, [:rows], "skipping unrecognized subscription: #{subscription.id}")
        []
    end
  end

  defp subscription_plan(subscription) do
    case subscription.subscription_items do
      [%{"item_price_id" => item_price_id} | _] ->
        Plan.by_store_product(:chargebee, item_price_id)

      _ ->
        nil
    end
  end

  defp one_time_rows(%{store_id: store_id, plan_id: plan_id}) when is_binary(store_id) do
    with {:ok, state} <- one_time_state(store_id) do
      case state do
        :perpetual ->
          {:ok,
           [
             %{
               kind: :one_time,
               store: :chargebee,
               plan_id: plan_id,
               entitled_until: nil,
               renews: nil,
               renewal_pending: nil,
               store_id: store_id
             }
           ]}

        :none ->
          {:ok, []}
      end
    end
  end

  defp one_time_rows(_), do: {:ok, []}

  # A lifetime missing from Chargebee may be a legacy Stripe purchase: only a failed payment or
  # a known refund revokes one.
  defp one_time_state(store_id) do
    case Chargebeex.Client.get("/transactions/#{store_id}") do
      {:ok, _, _, %{"transaction" => transaction}} -> payment_state(transaction)
      {:error, 404, _, _} -> {:ok, :perpetual}
      error -> failure(:one_time_state, store_id, error)
    end
  end

  @failed_statuses ["failure", "voided", "timeout"]

  defp payment_state(%{"status" => status}) when status in @failed_statuses, do: {:ok, :none}

  defp payment_state(%{"id" => id, "customer_id" => customer_id, "amount" => amount})
       when is_binary(customer_id) and is_integer(amount) and amount > 0 do
    case refunded_amount(customer_id, id) do
      {:ok, refunded} when refunded > 0 -> {:ok, :none}
      {:ok, _} -> {:ok, :perpetual}
      {:error, reason} -> {:error, reason}
    end
  end

  defp payment_state(_), do: {:ok, :perpetual}

  # Chargebee records a refund as its own transaction pointing at the payment through
  # refunded_txn_id, and doesn't update the payment. It ignores filters it doesn't know, so
  # refunded_txn_id can't be filtered on and is matched here.
  defp refunded_amount(customer_id, payment_id) do
    case Chargebeex.Client.get("/transactions", %{
           "customer_id[is]" => customer_id,
           "type[is]" => "refund",
           "limit" => 100
         }) do
      {:ok, _, _, %{"list" => list}} ->
        {:ok,
         list
         |> Enum.map(fn %{"transaction" => transaction} -> transaction end)
         |> Enum.filter(
           &(&1["refunded_txn_id"] == payment_id and &1["status"] not in @failed_statuses)
         )
         |> Enum.map(&(&1["amount"] || 0))
         |> Enum.sum()}

      error ->
        failure(:refunded_amount, customer_id, error)
    end
  end

  @doc "Cancels a subscription now, as a lifetime purchase replaces it."
  def cancel_subscription(subscription_id) do
    case Chargebeex.Action.generic_action(
           :post,
           "subscription",
           "cancel_for_items",
           subscription_id
         ) do
      {:ok, _} -> :ok
      error -> failure(:cancel_subscription, subscription_id, error)
    end
  end

  @doc "Cancels every live subscription of the customer, if there is one."
  def cancel_subscriptions(nil), do: :ok

  def cancel_subscriptions(customer_id) do
    case Chargebeex.Subscription.list(%{"customer_id[is]" => customer_id}) do
      {:ok, subscriptions, _} ->
        subscriptions
        |> Enum.filter(&(&1.status in @active_statuses))
        |> Enum.map(&cancel_subscription(&1.id))
        |> Enum.find(:ok, &(&1 != :ok))

      error ->
        failure(:cancel_subscriptions, customer_id, error)
    end
  end

  @doc "Opens a hosted checkout for the plan, replacing the plan of a live subscription."
  def checkout(
        %Customer{chargebee_id: customer_id} = customer,
        %Data.Plan{} = plan,
        subscription_id
      )
      when is_binary(customer_id) do
    {operation, items} =
      cond do
        not plan.recurring ->
          {"checkout_one_time_for_items",
           %{item_prices: [%{item_price_id: plan.chargebee_id}], currency_code: "usd"}}

        subscription_id ->
          {"checkout_existing_for_items",
           %{
             subscription: %{id: subscription_id},
             subscription_items: [%{item_price_id: plan.chargebee_id}],
             replace_item_list: true
           }}

        true ->
          {"checkout_new_for_items", %{subscription_items: [%{item_price_id: plan.chargebee_id}]}}
      end

    origin = Application.fetch_env!(:flirtual, :frontend_origin)

    params =
      Map.merge(items, %{
        layout: "in_app",
        embed: true,
        iframe_messaging: true,
        customer: %{id: customer_id, locale: locale(customer)},
        redirect_url: origin |> URI.merge("/subscription?success=true") |> URI.to_string(),
        cancel_url: origin |> URI.merge("/subscription") |> URI.to_string()
      })

    case Chargebeex.Action.generic_action_without_id(:post, "hosted_page", operation, params) do
      {:ok, %Chargebeex.HostedPage{} = page} ->
        {:ok,
         page
         |> Map.take([:id, :type, :url, :state, :embed, :created_at, :expires_at])
         |> Map.put(:object, "hosted_page")}

      error ->
        failure(:checkout, customer_id, error)
    end
  end

  @doc "Opens a portal session, where the customer manages their subscription and cards."
  def portal_session(%Customer{chargebee_id: customer_id} = customer)
      when is_binary(customer_id) do
    case Chargebeex.PortalSession.create(%{
           customer: %{id: customer_id, locale: locale(customer)}
         }) do
      {:ok, %Chargebeex.PortalSession{} = session} ->
        {:ok,
         session
         |> Map.take([
           :id,
           :token,
           :access_url,
           :status,
           :customer_id,
           :redirect_url,
           :created_at,
           :expires_at
         ])
         |> Map.put(:object, "portal_session")}

      error ->
        failure(:portal_session, customer_id, error)
    end
  end

  @doc "Creates the customer's Chargebee customer, returning its id."
  def create_customer(%Customer{} = customer) do
    case Chargebeex.Customer.create(%{email: to_string(customer.email), locale: locale(customer)}) do
      {:ok, %Chargebeex.Customer{id: id}} -> {:ok, id}
      error -> failure(:create_customer, customer.id, error)
    end
  end

  @doc "Brings the Chargebee customer's email and locale up to date."
  def update_customer(%Customer{chargebee_id: customer_id} = customer)
      when is_binary(customer_id) do
    case Chargebeex.Customer.update(customer_id, %{
           email: to_string(customer.email),
           locale: locale(customer)
         }) do
      {:ok, _} -> :ok
      error -> failure(:update_customer, customer_id, error)
    end
  end

  @doc "Deletes the Chargebee customer, if there is one."
  def delete_customer(nil), do: :ok

  def delete_customer(customer_id) when is_binary(customer_id) do
    case Chargebeex.Customer.delete(customer_id) do
      {:ok, _} ->
        :ok

      {:error, 404, _, _} ->
        :ok

      {:error, 400, _, %{"error_code" => "The resource is already scheduled for deletion"}} ->
        :ok

      reason ->
        Sentry.capture_message("Chargebee customer deletion failed",
          level: :error,
          extra: %{chargebee_customer: customer_id, reason: inspect(reason)}
        )

        failure(:delete_customer, customer_id, reason)
    end
  end

  # https://www.chargebee.com/docs/billing/2.0/customers/supported-locales
  @unsupported_locales ["ja", "ko", "nl", "ru", "sv"]

  defp locale(%Customer{} = customer) do
    case Customer.locale(customer) do
      locale when locale in @unsupported_locales -> "en"
      locale -> locale
    end
  end

  defp failure(source, id, {:error, 429, headers, _}) do
    seconds = retry_after(headers)
    log(:warning, [source, id], "rate limited, waiting #{seconds}s")
    {:error, Errors.ProviderUnavailable.exception(provider: :chargebee, reason: :rate_limited)}
  end

  defp failure(source, id, {:error, status, _, body}) do
    log(:error, [source, id], %{status: status, body: body})
    {:error, Errors.ProviderUnavailable.exception(provider: :chargebee, reason: status)}
  end

  defp failure(source, id, other) do
    log(:error, [source, id], other)
    {:error, Errors.ProviderUnavailable.exception(provider: :chargebee, reason: :unexpected)}
  end

  @default_retry_after 60
  @max_retry_after 3600

  defp retry_after(headers) do
    with {_, value} <- List.keyfind(headers, "retry-after", 0),
         {seconds, _} when seconds > 0 <- Integer.parse(value) do
      min(seconds, @max_retry_after)
    else
      _ -> @default_retry_after
    end
  end
end
