defmodule Flirtual.Checks.ActorHasTag do
  @moduledoc "Passes when the actor, a signed-in `Flirtual.Accounts.User`, carries the given tag."
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(options), do: "actor has the #{options[:tag]} tag"

  @impl true
  def match?(%Flirtual.Accounts.User{tags: tags}, _context, options), do: options[:tag] in tags
  def match?(_, _, _), do: false
end
