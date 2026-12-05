defmodule Flirtual.Profiles.Validations.Required do
  @moduledoc """
  Each field the `required` argument names has a value once the change applies, so the form
  step that sent it can't be saved without them. Blank text counts as no value; an empty list
  is a value.
  """
  use Ash.Resource.Validation

  alias Ash.Error.Changes.Required

  @impl true
  def validate(changeset, _options, _context) do
    changeset
    |> Ash.Changeset.get_argument(:required)
    |> List.wrap()
    |> Enum.filter(&blank?(Ash.Changeset.get_attribute(changeset, &1)))
    |> case do
      [] -> :ok
      fields -> {:error, Enum.map(fields, &Required.exception(field: &1, type: :attribute))}
    end
  end

  defp blank?(nil), do: true
  defp blank?(value) when is_binary(value), do: String.trim(value) == ""
  defp blank?(_), do: false

  @impl true
  def describe(_options), do: [message: "the fields named in required have values", vars: []]
end
