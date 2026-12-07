defmodule Flirtual.Accounts.Changes.RecordRemoval do
  @moduledoc """
  Records which admin removed someone's account, and tells the other admins. Account pruning
  removes accounts without an actor, and records nothing.
  """
  use Ash.Resource.Change

  alias Flirtual.{Discord, Moderation}

  @impl true
  def change(changeset, _options, %{actor: nil}), do: changeset

  def change(changeset, _options, %{actor: admin}) do
    Ash.Changeset.after_action(changeset, fn _changeset, user ->
      with {:ok, _} <-
             Moderation.record_event(:deleted, %{user_id: user.id, moderator_id: admin.id}),
           :ok <- Discord.deliver_webhook(:admin_deleted, user: user, moderator: admin),
           do: {:ok, user}
    end)
  end
end
