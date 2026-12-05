defmodule Flirtual.Profiles.Changes.UpdateStatus do
  @moduledoc """
  Recomputes the user's status (registered, onboarded, finished profile, visible) from their
  profile once it's saved, in the same transaction, so the answer carries the new status.
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, options, _context) do
    owner = Keyword.get(options, :owner, :user_id)

    Ash.Changeset.after_action(changeset, fn _changeset, record ->
      user = Flirtual.User.get(Map.fetch!(record, owner))

      with {:ok, _} <- Flirtual.User.update_status(user), do: {:ok, record}
    end)
  end

  @impl true
  def atomic(changeset, options, context), do: {:ok, change(changeset, options, context)}
end
