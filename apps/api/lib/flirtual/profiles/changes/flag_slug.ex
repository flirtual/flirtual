defmodule Flirtual.Profiles.Changes.FlagSlug do
  @moduledoc """
  Flags a new `slug` that matches moderation's flagged words or the hashes of banned users' names,
  in the same transaction: a hit records its event and queues its Discord webhook with the save.
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    if Ash.Changeset.changing_attribute?(changeset, :slug) do
      Ash.Changeset.after_action(changeset, fn _changeset, profile ->
        with :ok <- Flirtual.Moderation.Screening.check_flags(profile.user_id, profile.slug),
             :ok <- Flirtual.Moderation.check_hash(profile.user_id, "username", profile.slug),
             do: {:ok, profile}
      end)
    else
      changeset
    end
  end
end
