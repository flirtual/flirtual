defmodule Flirtual.Billing.Webhooks.Chargebee do
  @moduledoc """
  Chargebee's webhooks only say that a customer's purchases changed; each one queues a reconcile.
  A lifetime purchase is the exception, since no subscription records it: its transaction is
  recorded here, and any live subscription it replaces is cancelled.
  """
  use AshHooks.Provider

  require Ash.Query

  alias Flirtual.Billing
  alias Flirtual.Billing.{Customer, Entitlement, Webhooks}

  @impl true
  def verify_signature(_raw_body, ctx, secrets),
    do: Webhooks.Authorization.verify(ctx, "basic", secrets)

  def event_id(%{"id" => id}) when is_binary(id), do: {:ok, id}
  def event_id(_payload), do: :error

  @changes [
    "payment_succeeded",
    "subscription_started",
    "subscription_renewed",
    "subscription_changed",
    "subscription_reactivated",
    "subscription_resumed",
    "subscription_cancelled",
    "subscription_deleted",
    "subscription_paused",
    "payment_refunded",
    "refund_initiated"
  ]

  @impl true
  def parse_event_type(%{
        "event_type" => "payment_succeeded",
        "content" => %{"invoice" => %{"line_items" => [%{"entity_id" => "lifetime"}]}}
      }),
      do: {:ok, :lifetime_purchased}

  def parse_event_type(%{"event_type" => type}) when type in @changes, do: {:ok, :changed}
  def parse_event_type(%{"event_type" => type}) when is_binary(type), do: {:ok, :ignored}
  def parse_event_type(_payload), do: {:error, :malformed_payload}

  @impl true
  def handle_event(:ignored, _payload), do: {:ok, :ignored}

  def handle_event(:changed, %{"content" => content}) do
    case customer(content) do
      %Customer{} = customer -> queue_reconcile(customer)
      nil -> {:ok, :unknown_customer}
    end
  end

  def handle_event(:lifetime_purchased, %{
        "content" => %{
          "customer" => %{"id" => customer_id},
          "transaction" => %{"id" => transaction_id}
        }
      }) do
    with %Customer{} = customer <-
           Billing.get_customer_by_chargebee_id!(customer_id, authorize?: false),
         :ok <- cancel_live_subscription(customer),
         {:ok, _} <-
           Billing.record_purchase(
             %{
               user_id: customer.id,
               plan_id: "lifetime",
               store: :chargebee,
               store_id: transaction_id
             },
             authorize?: false
           ) do
      queue_reconcile(customer)
    else
      nil -> {:ok, :unknown_customer}
      {:error, reason} -> {:error, :retry, reason}
    end
  end

  def handle_event(_type, _payload), do: {:error, :permanent, :malformed_payload}

  defp customer(%{"customer" => %{"id" => customer_id}}),
    do: Billing.get_customer_by_chargebee_id!(customer_id, authorize?: false)

  defp customer(%{"subscription" => %{"id" => subscription_id}}) do
    case Billing.get_entitlement_by_store_id!(subscription_id, authorize?: false) do
      %Entitlement{user_id: user_id} -> Billing.get_customer!(user_id, authorize?: false)
      nil -> nil
    end
  end

  defp customer(_content), do: nil

  # A lifetime purchase replaces the subscription, which would otherwise keep charging.
  defp cancel_live_subscription(customer) do
    Entitlement
    |> Ash.Query.filter(
      user_id == ^customer.id and store == :chargebee and kind == :subscription and active and
        not is_nil(store_id)
    )
    |> Ash.read_one!(authorize?: false)
    |> case do
      %Entitlement{store_id: subscription_id} ->
        Billing.Chargebee.cancel_subscription(subscription_id)

      nil ->
        :ok
    end
  end

  defp queue_reconcile(customer) do
    Billing.queue_reconcile(customer)
    {:ok, :queued}
  end
end
