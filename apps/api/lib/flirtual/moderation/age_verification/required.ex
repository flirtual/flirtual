defmodule Flirtual.Moderation.AgeVerification.Required do
  @moduledoc "The actor is banned as underage, and hasn't passed an age check since."
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_), do: "actor must verify their age to lift their ban"

  @impl true
  def match?(%{id: id}, _context, _options),
    do: Flirtual.Moderation.AgeVerification.required?(id)

  def match?(_, _, _), do: false
end
