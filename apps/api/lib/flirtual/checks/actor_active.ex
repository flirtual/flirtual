defmodule Flirtual.Checks.ActorActive do
  @moduledoc "Passes when the actor, a signed-in `Flirtual.Accounts.User`, hasn't deactivated their account."
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_options), do: "actor's account is active"

  @impl true
  def match?(%Flirtual.Accounts.User{deactivated_at: nil}, _context, _options), do: true
  def match?(_, _, _), do: false
end
