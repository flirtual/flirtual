defmodule Flirtual.Accounts.Changes.RecordEmailHash do
  @moduledoc """
  Records the new email's hash against the user, and tells moderators when another account,
  or a banned one, has used it (`Flirtual.Moderation.Hash`).
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, record ->
      with :ok <- Flirtual.Moderation.check_hash(record.id, "email", record.email),
           do: {:ok, record}
    end)
  end
end
