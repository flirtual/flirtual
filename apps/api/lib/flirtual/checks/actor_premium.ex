defmodule Flirtual.Checks.ActorPremium do
  @moduledoc "Passes when the actor, a signed-in `Flirtual.Accounts.User`, has Premium."
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_options), do: "actor has Premium"

  @impl true
  def match?(%Flirtual.Accounts.User{entitlements: entitlements}, _context, _options),
    do: Flirtual.Billing.Entitlement.premium?(entitlements)

  def match?(_, _, _), do: false
end
