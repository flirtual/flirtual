defmodule Flirtual.Profiles.Tags do
  @moduledoc """
  The tags a profile holds, one list per data file (`genders`, `interests`, …), and how
  matchmaking reads them: pronouns aside, and aliases and pairs resolved to the entries they
  stand for.
  """

  @fields [:genders, :sexualities, :interests, :games, :platforms, :kinks]

  @doc "The profile fields that hold tags."
  def fields, do: @fields

  @doc "Every tag the profile holds."
  def all(profile), do: Enum.flat_map(@fields, &Map.fetch!(profile, &1))

  def pronoun?(%Flirtual.Data.Gender{pronoun: true}), do: true
  def pronoun?(_), do: false

  def reject_pronouns(tags) when is_list(tags), do: Enum.reject(tags, &pronoun?/1)

  @doc "Each tag as the entry it is an alias of, if any."
  def normalize_aliases(tags) when is_list(tags), do: resolve(tags, :alias_of)

  @doc "Each tag as the entry it pairs with, if any (a kink's counterpart)."
  def normalize_pairs(tags) when is_list(tags), do: resolve(tags, :pair)

  defp resolve(tags, field) do
    tags
    |> Enum.map(fn tag ->
      case Map.get(tag, field) do
        id when is_binary(id) -> tag.__struct__.get(id)
        nil -> tag
      end
    end)
    |> Enum.uniq_by(& &1.id)
  end
end
