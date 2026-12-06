defmodule Flirtual.Checks.FeedbackBot do
  @moduledoc "Passes when the actor is the feedback bot, `Flirtual.FeedbackBot`."
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_options), do: "actor is the feedback bot"

  @impl true
  def match?(%Flirtual.FeedbackBot{}, _context, _options), do: true
  def match?(_, _, _), do: false
end
