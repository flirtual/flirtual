defmodule Flirtual.Profiles.Changes.AdvancedFilterValue do
  @moduledoc """
  Lowercases a filter's value, except in the categories whose values are `packages/data` ids,
  which are already stored as written.
  """
  use Ash.Resource.Change

  alias Flirtual.User.Profile.AdvancedFilter, as: Categories

  @impl true
  def change(changeset, _options, _context) do
    category = Ash.Changeset.get_attribute(changeset, :category)
    value = Ash.Changeset.get_attribute(changeset, :value)

    if is_binary(value) and is_nil(Categories.entry_module(category)),
      do: Ash.Changeset.change_attribute(changeset, :value, String.downcase(value)),
      else: changeset
  end
end
