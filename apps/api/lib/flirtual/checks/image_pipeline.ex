defmodule Flirtual.Checks.ImagePipeline do
  @moduledoc "Passes when the actor is the image pipeline, `Flirtual.Media.Pipeline`."
  use Ash.Policy.SimpleCheck

  @impl true
  def describe(_options), do: "actor is the image pipeline"

  @impl true
  def match?(%Flirtual.Media.Pipeline{}, _context, _options), do: true
  def match?(_, _, _), do: false
end
