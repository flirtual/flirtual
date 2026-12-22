defmodule Flirtual.Profiles.Validations.Genders do
  @moduledoc """
  Chosen genders include one that isn't a pronoun, which matchmaking needs, and none that
  conflict with each other.
  """
  use Ash.Resource.Validation

  alias Flirtual.Errors.InvalidInput
  alias Flirtual.Profiles.Tags

  @impl true
  def validate(changeset, _options, _context) do
    with true <- Ash.Changeset.changing_attribute?(changeset, :genders),
         [_ | _] = genders <- Ash.Changeset.get_attribute(changeset, :genders) do
      ids = MapSet.new(genders, & &1.id)

      cond do
        Enum.all?(genders, &Tags.pronoun?/1) ->
          invalid(:genders_only_pronouns)

        Enum.any?(genders, fn gender ->
          gender.conflicts |> List.wrap() |> Enum.any?(&MapSet.member?(ids, &1))
        end) ->
          invalid(:genders_conflict)

        true ->
          :ok
      end
    else
      _ -> :ok
    end
  end

  defp invalid(code), do: {:error, InvalidInput.exception(field: :genders, code: code)}

  @impl true
  def describe(_options),
    do: [message: "genders must include a non-pronoun gender and no conflicts", vars: []]
end
