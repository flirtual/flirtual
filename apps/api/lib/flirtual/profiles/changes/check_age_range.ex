defmodule Flirtual.Profiles.Changes.CheckAgeRange do
  @moduledoc """
  Flags a profile that narrows its age range to exactly 18 for moderators, after the
  transaction, since it notifies Discord.
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_transaction(changeset, fn
      changeset, {:ok, preferences} ->
        :ok = Flirtual.Flag.check_age_range(changeset.data, preferences)
        {:ok, preferences}

      _changeset, error ->
        error
    end)
  end
end
