defmodule Flirtual.Accounts.Preparations.FilterByReference do
  @moduledoc """
  Filters to the user an id argument names, by the field holding their id, or to the profile a
  `Flirtual.Profiles.ProfileReference` argument names, by that field or the profile's slug.
  """
  use Ash.Resource.Preparation

  require Ash.Query

  @impl true
  def init(options), do: {:ok, Keyword.put_new(options, :field, :id)}

  @impl true
  def prepare(query, options, _context) do
    field = options[:field]

    case Ash.Query.get_argument(query, options[:argument]) do
      %Ash.Union{type: :id, value: id} -> Ash.Query.filter(query, ^ref(field) == ^id)
      %Ash.Union{type: :slug, value: slug} -> Ash.Query.filter(query, slug == ^slug)
      id -> Ash.Query.filter(query, ^ref(field) == ^id)
    end
  end
end
