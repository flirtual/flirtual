defmodule Flirtual.Billing.Webhooks.RevenueCat do
  @moduledoc """
  RevenueCat's webhooks only say that a customer's purchases changed; each one queues a
  reconcile. A purchase RevenueCat hasn't indexed yet, or one made under an anonymous id our SDK
  hasn't claimed, fails so that RevenueCat delivers it again.
  """
  use AshHooks.Provider

  alias Flirtual.Billing
  alias Flirtual.Billing.{Customer, RevenueCat, WebhookReceipt, Webhooks}
  alias Flirtual.{Accounts, Discord, Moderation}

  # Deliveries of one event, after which an unclaimed anonymous purchase is reported instead of
  # retried.
  @max_attempts 6

  @impl true
  def verify_signature(_raw_body, ctx, secrets),
    do: Webhooks.Authorization.verify(ctx, "bearer", secrets)

  def event_id(%{"event" => %{"id" => id}}) when is_binary(id), do: {:ok, id}
  def event_id(_payload), do: :error

  @purchases [
    "INITIAL_PURCHASE",
    "RENEWAL",
    "UNCANCELLATION",
    "NON_RENEWING_PURCHASE",
    "PRODUCT_CHANGE"
  ]

  @changes [
    "EXPIRATION",
    "CANCELLATION",
    "BILLING_ISSUE",
    "SUBSCRIPTION_PAUSED",
    "SUBSCRIPTION_EXTENDED",
    "REFUND",
    "REFUND_REVERSED",
    "TEMPORARY_ENTITLEMENT_GRANT"
  ]

  @impl true
  def parse_event_type(%{"event" => %{"type" => type}}) when type in @purchases,
    do: {:ok, :purchased}

  def parse_event_type(%{"event" => %{"type" => type}}) when type in @changes, do: {:ok, :changed}
  def parse_event_type(%{"event" => %{"type" => "TRANSFER"}}), do: {:ok, :transferred}
  def parse_event_type(%{"event" => %{"type" => type}}) when is_binary(type), do: {:ok, :ignored}
  def parse_event_type(_payload), do: {:error, :malformed_payload}

  @impl true
  def handle_event(type, payload, context) do
    case handle(type, payload["event"]) do
      {:error, :retry, reason} -> retry_or_give_up(payload["event"], reason, context)
      result -> result
    end
  end

  @impl true
  def handle_event(type, payload), do: handle(type, payload["event"])

  defp handle(:ignored, _event), do: {:ok, :ignored}

  defp handle(:purchased, %{"app_user_id" => app_user_id}) do
    with {:ok, customer} <- resolve(app_user_id),
         {:ok, true} <- RevenueCat.premium?(customer.revenuecat_id) do
      Billing.queue_reconcile(customer)
      {:ok, :queued}
    else
      {:ok, false} -> {:error, :retry, :not_indexed}
      {:unknown, reason} -> {:ok, reason}
      {:error, reason} -> {:error, :retry, reason}
    end
  end

  defp handle(:changed, %{"app_user_id" => app_user_id}) do
    case resolve(app_user_id) do
      {:ok, customer} ->
        Billing.queue_reconcile(customer)
        {:ok, :queued}

      {:unknown, reason} ->
        {:ok, reason}

      {:error, :unclaimed} ->
        {:ok, :unknown_customer}
    end
  end

  # RevenueCat moved purchases between customers: both sides reconcile, and moderators hear
  # about it, since it can mean one person behind two accounts.
  defp handle(:transferred, event) do
    from_id = event |> Map.get("transferred_from", []) |> List.first()
    to_id = event |> Map.get("transferred_to", []) |> List.first()
    store = event["store"]
    from_customer = customer(from_id)
    to_customer = customer(to_id)
    from_user = from_customer && user(from_customer.id)
    to_user = to_customer && user(to_customer.id)

    with {:ok, _} <-
           Moderation.record_event(:subscription_transferred, %{
             user_id: to_user && to_user.id,
             details: %{
               duplicate_user_ids: if(from_user, do: [from_user.id], else: []),
               from_revenuecat_id: from_id,
               to_revenuecat_id: to_id,
               store: store
             }
           }),
         :ok <-
           Discord.deliver_webhook(:subscription_transferred,
             from_user: from_user,
             from_revenuecat_id: from_id,
             to_user: to_user,
             to_revenuecat_id: to_id,
             store: store
           ) do
      Enum.each([from_customer, to_customer], &(&1 && Billing.queue_reconcile(&1)))
      {:ok, :queued}
    else
      {:error, reason} -> {:error, :retry, reason}
    end
  end

  defp handle(_type, _event), do: {:error, :permanent, :malformed_payload}

  # An anonymous id is a customer our SDK hasn't claimed yet; RevenueCat knows which of ours it
  # became once it has.
  defp resolve(app_user_id) do
    if RevenueCat.anonymous_id?(app_user_id) do
      case RevenueCat.original_id(app_user_id) |> customer() do
        %Customer{} = customer -> {:ok, customer}
        nil -> {:error, :unclaimed}
      end
    else
      case customer(app_user_id) do
        %Customer{} = customer -> {:ok, customer}
        nil -> {:unknown, :unknown_customer}
      end
    end
  end

  defp customer(revenuecat_id) when is_binary(revenuecat_id) do
    case Flirtual.LegacyShortUUID.decode(revenuecat_id) do
      {:ok, _} -> Billing.get_customer_by_revenuecat_id!(revenuecat_id, authorize?: false)
      {:error, _} -> nil
    end
  end

  defp customer(_), do: nil

  defp retry_or_give_up(event, reason, context) do
    receipt = Ash.get!(WebhookReceipt, context.delivery_id, authorize?: false)

    cond do
      receipt.attempts < @max_attempts -> {:error, :retry, reason}
      not RevenueCat.anonymous_id?(event["app_user_id"]) -> {:error, :permanent, reason}
      RevenueCat.unclaimed?(event["app_user_id"]) -> report_unclaimed(event)
      # Moved to the real customer, whose own webhook reconciled it, or expired.
      true -> {:ok, :claimed_elsewhere}
    end
  end

  defp report_unclaimed(event) do
    Sentry.capture_message("Unclaimed RevenueCat purchase",
      level: :warning,
      tags: %{
        revenuecat_store: to_string(event["store"] || "unknown"),
        revenuecat_event_type: to_string(event["type"] || "unknown")
      },
      extra: %{
        revenuecat_customer: event["app_user_id"],
        store_order: event["original_transaction_id"] || event["transaction_id"],
        event_id: event["id"],
        expires_at: event["expiration_at_ms"]
      }
    )

    {:ok, :unclaimed}
  end

  defp user(id), do: Accounts.get_user!(id, authorize?: false, not_found_error?: false)
end
