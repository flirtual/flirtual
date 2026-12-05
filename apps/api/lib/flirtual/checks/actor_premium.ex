defmodule Flirtual.Checks.ActorPremium do
  @moduledoc "Passes when the actor, a signed-in `Flirtual.User`, has Premium."
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_options), do: "actor has Premium"

  @impl true
  def match?(%Flirtual.User{entitlements: entitlements}, _context, _options),
    do: Flirtual.Billing.Entitlement.premium?(entitlements)

  def match?(_, _, _), do: false
end
