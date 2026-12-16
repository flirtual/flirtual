defmodule Flirtual.Accounts.Changes.RecomputeStatus do
  @moduledoc """
  Sets the user's status to what their account and profile call for now
  (`Flirtual.Accounts.User.Status`). Someone hidden, banned or deactivated is disconnected from
  the chat, and their matches hear when they start or stop being visible.
  """
  use Ash.Resource.Change

  alias Flirtual.Accounts.User.Status
  alias Flirtual.Chat

  @impl true
  def change(changeset, _options, _context) do
    user = Ash.load!(changeset.data, Status.load(), authorize?: false, reuse_values?: false)
    status = Status.of(user)
    was_visible? = user.status == :visible

    changeset
    |> Ash.Changeset.force_change_attribute(:status, status)
    |> Ash.Changeset.after_action(fn _changeset, updated ->
      if (was_visible? and status != :visible) or not is_nil(updated.banned_at) or
           not is_nil(updated.deactivated_at),
         do: Chat.disconnect(updated.id)

      if was_visible? != (status == :visible), do: Chat.visibility_changed(updated.id)

      {:ok, updated}
    end)
  end
end
