defmodule Flirtual.Profiles.Validations.PersonalityEnabled do
  @moduledoc "Personality answers can only change while the personality feature is on."
  use Ash.Resource.Validation

  @impl true
  def validate(_changeset, _options, _context) do
    if Flirtual.Features.personality?(),
      do: :ok,
      else: {:error, field: :question0, message: "personality is turned off"}
  end

  @impl true
  def describe(_options), do: [message: "personality must be turned on", vars: []]
end
