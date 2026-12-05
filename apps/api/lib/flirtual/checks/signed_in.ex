defmodule Flirtual.Checks.SignedIn do
  @moduledoc "Passes when the actor is a signed-in `Flirtual.User`."
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_options), do: "actor is a signed-in user"

  @impl true
  def match?(%Flirtual.User{}, _context, _options), do: true
  def match?(_, _, _), do: false
end
