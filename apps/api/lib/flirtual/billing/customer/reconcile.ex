defmodule Flirtual.Billing.Customer.Reconcile do
  @moduledoc """
  Asks the stores what the customer holds, outside any transaction, then writes it to their
  entitlements under a row lock, as `Flirtual.Billing.Reconciliation` decides.
  """
  use Ash.Resource.ManualUpdate

  require Ash.Query

  alias Flirtual.Billing.{Chargebee, Entitlement, Premium, Reconciliation, RevenueCat}
  alias Flirtual.Repo

  @backoff [30, 90, 300, 900, 1800, 3600, 7200]

  @doc "Seconds before a failed reconcile's next attempt."
  def backoff(%Oban.Job{attempt: attempt}),
    do: Enum.at(@backoff, attempt - 1, List.last(@backoff))

  @impl true
  def update(changeset, _options, _context) do
    customer = changeset.data
    reconciled_at = DateTime.utc_now() |> DateTime.truncate(:second)

    stores = RevenueCat.stores() ++ Chargebee.stores()

    with {:ok, reported} <- reported(customer),
         {:ok, _} <- Repo.transaction(fn -> write(customer, stores, reported, reconciled_at) end) do
      {:ok, customer}
    end
  end

  defp reported(customer) do
    lifetime =
      Entitlement
      |> Ash.Query.filter(user_id == ^customer.id and store == :chargebee and kind == :one_time)
      |> Ash.read_one!(authorize?: false)

    with {:ok, revenuecat} <- RevenueCat.rows(customer.revenuecat_id),
         {:ok, chargebee} <- Chargebee.rows(customer.chargebee_id, lifetime) do
      {:ok, revenuecat ++ chargebee}
    end
  end

  defp write(customer, stores, reported, reconciled_at) do
    entitlements =
      Entitlement
      |> Ash.Query.for_read(:by_user, %{user_id: customer.id})
      |> Ash.Query.lock(:for_update)
      |> Ash.read!(authorize?: false)

    case Reconciliation.plan(entitlements, stores, reported, reconciled_at) do
      :fresher ->
        :ok

      %{writes: writes, premium: premium} ->
        Enum.each(writes, &apply_write(&1, customer.id))

        case premium do
          :started -> :ok = Premium.started(customer.id)
          :ended -> :ok = Premium.ended(customer.id)
          :unchanged -> :ok
        end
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
