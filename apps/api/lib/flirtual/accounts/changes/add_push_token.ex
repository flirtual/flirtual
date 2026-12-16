defmodule Flirtual.Accounts.Changes.AddPushToken do
  @moduledoc """
  Adds the `token` argument to the user's push tokens of its `type` (`apns` or `fcm`), unless
  they have it, in one statement, so two devices signing in at once both keep theirs. A token a
  banned user had is flagged (`Flirtual.Moderation.Hash`). While TalkJS runs the chat, it
  gets the user's tokens from the push notifications' `:sync_talkjs` job, which retries on
  its own rather than failing the save.
  """
  use Ash.Resource.Change

  import Ash.Expr

  alias Flirtual.Accounts.PushNotifications
  alias Flirtual.{Moderation, Talkjs}

  @impl true
  def change(changeset, _options, _context), do: add(changeset)

  @impl true
  def atomic(changeset, _options, _context), do: {:ok, add(changeset)}

  defp add(changeset) do
    type = Ash.Changeset.get_argument(changeset, :type)
    token = Ash.Changeset.get_argument(changeset, :token)
    field = :"#{type}_tokens"

    changeset
    # `{:atomic, _}`: Ash can't cast an expression to a list type, and this one is a list already.
    |> Ash.Changeset.atomic_update(
      field,
      {:atomic,
       expr(
         fragment(
           "case when ? = any(?) then ? else array_append(?, ?) end",
           ^token,
           ^ref(field),
           ^ref(field),
           ^ref(field),
           ^token
         )
       )}
    )
    |> Ash.Changeset.after_action(fn _changeset, user ->
      with :ok <- Moderation.check_hash(user.id, "#{String.upcase(to_string(type))} token", token) do
        if Talkjs.configured?(), do: sync_talkjs(user.id)
        {:ok, user}
      end
    end)
  end

  defp sync_talkjs(user_id) do
    PushNotifications
    |> Ash.get!(user_id, authorize?: false)
    |> AshOban.run_trigger(:sync_talkjs)
  end
end
