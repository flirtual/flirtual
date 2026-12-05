defmodule Flirtual.Checks.ActorIsPremium do
  @moduledoc "Passes when the actor, a signed-in `Flirtual.User`, has an active premium plan."
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_options), do: "actor has premium"

  @impl true
  def match?(%Flirtual.User{entitlements: entitlements}, _context, _options),
    do: Flirtual.Entitlement.premium?(entitlements)

  def match?(_, _, _), do: false
end
