defmodule Flirtual.Billing.Customer.Forget do
  @moduledoc """
  Deletes a deleted user's Chargebee and RevenueCat customers, from the ids the account held,
  in the deletion's transaction: a store that fails fails the deletion. Deleting one already
  gone succeeds, and RevenueCat is skipped where it isn't configured.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Billing.{Chargebee, RevenueCat}
  alias Flirtual.Billing.Errors.ProviderUnavailable

  @impl true
  def run(input, _options, _context) do
    %{chargebee_id: chargebee_id, revenuecat_id: revenuecat_id} = input.arguments

    with :ok <- Chargebee.delete_customer(chargebee_id),
         do: forget_revenuecat(revenuecat_id)
  end

  defp forget_revenuecat(revenuecat_id) do
    if RevenueCat.configured?() do
      with :ok <- RevenueCat.cancel_subscriptions(revenuecat_id),
           do: revenuecat(RevenueCat.delete_customer(revenuecat_id))
    else
      :ok
    end
  end

  defp revenuecat(:ok), do: :ok

  defp revenuecat({:error, reason}),
    do: {:error, ProviderUnavailable.exception(provider: :revenuecat, reason: reason)}
end
