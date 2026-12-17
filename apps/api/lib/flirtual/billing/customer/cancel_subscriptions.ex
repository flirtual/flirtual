defmodule Flirtual.Billing.Customer.CancelSubscriptions do
  @moduledoc """
  Cancels a deleted, retained user's Chargebee and Play subscriptions, from the ids the account
  holds, in the deferred deletion's transaction: a store that fails fails it. RevenueCat is
  skipped where it isn't configured.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Billing.{Chargebee, RevenueCat}

  @impl true
  def run(input, _options, _context) do
    %{chargebee_id: chargebee_id, revenuecat_id: revenuecat_id} = input.arguments

    with :ok <- Chargebee.cancel_subscriptions(chargebee_id) do
      if RevenueCat.configured?(), do: RevenueCat.cancel_subscriptions(revenuecat_id), else: :ok
    end
  end
end
