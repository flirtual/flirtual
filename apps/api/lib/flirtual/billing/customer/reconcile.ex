defmodule Flirtual.Billing.Customer.Reconcile do
  @moduledoc """
  Writes what the stores reported (`Flirtual.Billing.Customer.FetchStoreHoldings`) to the customer's
  entitlements under a row lock, as `Flirtual.Billing.Reconciliation` decides, and returns the
  customer with whether Premium `:started`, `:ended` or is `:unchanged` as its `:premium`
  metadata.
  """
  use Ash.Resource.ManualUpdate

  alias Flirtual.Billing.{Chargebee, Entitlement, Reconciliation, RevenueCat}

  @backoff [30, 90, 300, 900, 1800, 3600, 7200]

  @doc "Seconds before a failed reconcile's next attempt."
  def backoff(%Oban.Job{attempt: attempt}),
    do: Enum.at(@backoff, attempt - 1, List.last(@backoff))

  @impl true
  def update(changeset, _options, _context) do
    customer = changeset.data
    reconciled_at = DateTime.utc_now() |> DateTime.truncate(:second)
    stores = RevenueCat.stores() ++ Chargebee.stores()
    premium = write(customer, stores, changeset.context.reported, reconciled_at)

    {:ok, Ash.Resource.put_metadata(customer, :premium, premium)}
  end

  defp write(customer, stores, reported, reconciled_at) do
    entitlements =
      Entitlement
      |> Ash.Query.for_read(:by_user, %{user_id: customer.id})
      |> Ash.Query.lock(:for_update)
      |> Ash.read!(authorize?: false)

    case Reconciliation.plan(entitlements, stores, reported, reconciled_at) do
      :fresher ->
        :unchanged

      %{writes: writes, premium: premium} ->
        Enum.each(writes, &apply_write(&1, customer.id))
        premium
    end
  end

  defp apply_write({:create, changes}, user_id) do
    Entitlement
    |> Ash.Changeset.for_create(:reconcile_create, Map.put(changes, :user_id, user_id))
    |> Ash.create!(authorize?: false)
  end

  defp apply_write({:update, entitlement, changes}, _user_id) do
    entitlement
    |> Ash.Changeset.for_update(:reconcile_update, Map.drop(changes, [:kind, :store]))
    |> Ash.update!(authorize?: false)
  end
end
