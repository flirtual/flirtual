defmodule Flirtual.Accounts.Changes.SyncPushTokens do
  @moduledoc """
  Gives TalkJS the user's push tokens while their message notifications are on, and takes them
  back when they're off, once the transaction is over. Its error fails the action, so the job
  that runs it retries.
  """
  use Ash.Resource.Change

  alias Flirtual.Talkjs

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_transaction(changeset, fn
      _changeset, {:ok, push_notifications} ->
        user =
          Flirtual.Accounts.get_user!(push_notifications.preferences_id, authorize?: false)

        result =
          if push_notifications.messages,
            do: Talkjs.update_push_tokens(user),
            else: Talkjs.remove_push_tokens(user)

        with {:ok, _} <- result, do: {:ok, push_notifications}

      _changeset, error ->
        error
    end)
  end
end
