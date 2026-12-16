defmodule Flirtual.Billing.Customer.FetchStoreHoldings do
  @moduledoc """
  Asks each store what the customer holds before the reconcile's transaction opens, so no row
  lock waits on a store, and puts their answers in the changeset's context.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.Billing.{Chargebee, Entitlement, RevenueCat}

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.before_transaction(changeset, fn changeset ->
      case reported(changeset.data) do
        {:ok, reported} -> Ash.Changeset.set_context(changeset, %{reported: reported})
        {:error, error} -> Ash.Changeset.add_error(changeset, error)
      end
    end)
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
end
