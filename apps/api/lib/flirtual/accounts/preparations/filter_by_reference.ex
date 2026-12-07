defmodule Flirtual.Accounts.Preparations.FilterByReference do
  @moduledoc """
  Filters to the user a `Flirtual.Accounts.UserReference` or `Flirtual.Profiles.ProfileReference`
  argument names, by the field holding their id, or by the profile's slug. `me` finds nobody
  when nobody is signed in.
  """
  use Ash.Resource.Preparation

  require Ash.Query

  alias Flirtual.Accounts.User

  @impl true
  def init(options), do: {:ok, Keyword.put_new(options, :field, :id)}

  @impl true
  def prepare(query, options, context) do
    field = options[:field]

    case {Ash.Query.get_argument(query, options[:argument]), context.actor} do
      {%Ash.Union{type: :me}, %User{id: id}} -> Ash.Query.filter(query, ^ref(field) == ^id)
      {%Ash.Union{type: :me}, _actor} -> Ash.Query.filter(query, false)
      {%Ash.Union{type: :id, value: id}, _actor} -> Ash.Query.filter(query, ^ref(field) == ^id)
      {%Ash.Union{type: :slug, value: slug}, _actor} -> Ash.Query.filter(query, slug == ^slug)
    end
  end
end
