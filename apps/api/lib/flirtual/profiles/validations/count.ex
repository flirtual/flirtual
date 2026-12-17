defmodule Flirtual.Profiles.Validations.Count do
  @moduledoc """
  A list attribute or argument holds between `min` and `max` items, checked only when it's sent
  or changes, so a limit added later never blocks saving an unrelated field. With `feature`, only
  while that feature is on.
  """
  use Ash.Resource.Validation

  alias Ash.Error.Changes.InvalidAttribute
  alias Flirtual.Features

  @impl true
  def init(options) do
    if is_atom(options[:field]),
      do: {:ok, Keyword.put_new(options, :min, 0)},
      else: {:error, "`field` must name an attribute or argument"}
  end

  @impl true
  def validate(changeset, options, _context) do
    field = options[:field]

    with true <- enabled?(options[:feature]),
         {:ok, value} <- fetch(changeset, field) do
      count = length(List.wrap(value))

      cond do
        count < options[:min] ->
          {:error,
           InvalidAttribute.exception(
             field: field,
             message: "must have at least %{count}",
             vars: [count: options[:min]]
           )}

        options[:max] && count > options[:max] ->
          {:error,
           InvalidAttribute.exception(
             field: field,
             message: "must have at most %{count}",
             vars: [count: options[:max]]
           )}

        true ->
          :ok
      end
    else
      _ -> :ok
    end
  end

  def sent?(changeset, field),
    do:
      Ash.Changeset.changing_attribute?(changeset, field) or
        Map.has_key?(changeset.params, field) or
        Map.has_key?(changeset.params, to_string(field))

  defp enabled?(nil), do: true
  defp enabled?(feature), do: apply(Features, feature, [])

  defp fetch(changeset, field) do
    cond do
      Map.has_key?(changeset.arguments, field) ->
        {:ok, Map.fetch!(changeset.arguments, field)}

      sent?(changeset, field) ->
        {:ok, Ash.Changeset.get_attribute(changeset, field)}

      true ->
        :unchanged
    end
  end

  @impl true
  def describe(options),
    do: [message: "#{options[:field]} must have between %{min} and %{max}", vars: options]
end
