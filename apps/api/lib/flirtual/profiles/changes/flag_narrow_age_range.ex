defmodule Flirtual.Profiles.Changes.FlagNarrowAgeRange do
  @moduledoc """
  Flags a profile that narrows its age range to exactly 18 for moderators, in the same
  transaction: the Discord webhook is queued with the save.
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn changeset, preferences ->
      with :ok <- Flirtual.Moderation.Screening.check_age_range(changeset.data, preferences),
           do: {:ok, preferences}
    end)
  end
end
