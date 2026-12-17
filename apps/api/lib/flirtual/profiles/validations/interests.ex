defmodule Flirtual.Profiles.Validations.Interests do
  @moduledoc """
  Interests and custom interests together number between 1 and 10, checked when either is sent or
  changes.
  Custom interests only count while the feature is on.
  """
  use Ash.Resource.Validation

  alias Ash.Error.Changes.InvalidAttribute
  alias Flirtual.Features
  alias Flirtual.Profiles.Validations.Count

  @min 1
  @max 10

  @impl true
  def validate(changeset, _options, _context) do
    if Count.sent?(changeset, :interests) or Count.sent?(changeset, :custom_interests) do
      custom =
        if Features.custom_interests?(),
          do: Ash.Changeset.get_attribute(changeset, :custom_interests) || [],
          else: []

      count = length(Ash.Changeset.get_attribute(changeset, :interests) || []) + length(custom)

      if count in @min..@max,
        do: :ok,
        else:
          {:error,
           InvalidAttribute.exception(
             field: :interests,
             message: "must number between %{min} and %{max}, with custom interests",
             vars: [min: @min, max: @max]
           )}
    else
      :ok
    end
  end

  @impl true
  def describe(_options),
    do: [message: "interests must number between %{min} and %{max}", vars: [min: @min, max: @max]]
end
