defmodule Flirtual.Profiles.Changes.DefaultSlug do
  @moduledoc "Gives a new profile its owner's id, lowercased and cut to 20 characters, as its slug."
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.before_action(changeset, fn changeset ->
      user_id = Ash.Changeset.get_attribute(changeset, :user_id)

      if Ash.Changeset.get_attribute(changeset, :slug),
        do: changeset,
        else:
          Ash.Changeset.force_change_attribute(
            changeset,
            :slug,
            user_id |> String.downcase(:ascii) |> String.slice(0..19)
          )
    end)
  end
end
