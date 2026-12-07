defmodule Flirtual.Checks.ActorAcknowledged do
  @moduledoc """
  Passes when the actor, a signed-in `Flirtual.Accounts.User`, has no moderator message waiting to be
  acknowledged.
  """
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_options), do: "actor has acknowledged every moderator message"

  @impl true
  def match?(%Flirtual.Accounts.User{moderator_message: nil}, _context, _options), do: true
  def match?(_, _, _), do: false
end
