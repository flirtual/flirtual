defmodule Flirtual.Billing.Customer.FetchStoreHoldings do
  @moduledoc """
  Asks each store what the customer holds before the reconcile's transaction opens, so no row
  lock waits on a store, and puts their answers, with when it asked, in the changeset's context.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.Billing.{Chargebee, Entitlement, RevenueCat}
  alias Flirtual.Billing.Errors.ProviderUnavailable

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.before_transaction(changeset, fn changeset ->
      reconciled_at = DateTime.utc_now() |> DateTime.truncate(:second)
      job? = get_in(changeset.context, [:private, :ash_oban?]) == true

      case reported(changeset.data) do
        {:ok, reported} ->
          Ash.Changeset.set_context(changeset, %{reported: reported, reconciled_at: reconciled_at})

        {:error, %ProviderUnavailable{retry_after: seconds}}
        when is_integer(seconds) and job? ->
          Ash.Changeset.add_error(
            changeset,
            AshOban.Errors.SnoozeJob.exception(snooze_for: seconds)
          )

        {:error, error} ->
          Ash.Changeset.add_error(changeset, error)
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
