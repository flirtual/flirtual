defmodule Flirtual.Profiles.Changes.CheckAgeRange do
  @moduledoc """
  Flags a profile that narrows its age range to exactly 18 for moderators, after the
  transaction, since it notifies Discord.
  """
  use Ash.Resource.Change

  alias Flirtual.User.Profile.Preferences

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_transaction(changeset, fn
      changeset, {:ok, preferences} ->
        :ok = Flirtual.Flag.check_age_range(legacy(changeset.data), legacy(preferences))
        {:ok, preferences}

      _changeset, error ->
        error
    end)
  end

  # Moderation's check matches on preferences as `Flirtual.User.Profile.Preferences` holds them.
  defp legacy(preferences),
    do: %Preferences{
      profile_id: preferences.profile_id,
      agemin: preferences.agemin,
      agemax: preferences.agemax
    }
end
