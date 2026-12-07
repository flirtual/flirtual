defmodule Flirtual.Accounts.Changes.RemovePushToken do
  @moduledoc """
  Drops the `token` argument from the user's push tokens of its `type` (`apns` or `fcm`), in one
  statement. While TalkJS runs the chat, the push notifications' `:sync_talkjs` job takes it
  back there too.
  """
  use Ash.Resource.Change

  alias Flirtual.Accounts.PushNotifications
  alias Flirtual.Talkjs

  @impl true
  def change(changeset, _options, _context), do: remove(changeset)

  @impl true
  def atomic(changeset, _options, _context), do: {:ok, remove(changeset)}

  defp remove(changeset) do
    token = Ash.Changeset.get_argument(changeset, :token)
    field = :"#{Ash.Changeset.get_argument(changeset, :type)}_tokens"

    changeset
    # `{:atomic, _}`: Ash can't cast an expression to a list type, and this one is a list already.
    |> Ash.Changeset.atomic_update(
      field,
      {:atomic, expr(fragment("array_remove(?, ?)", ^ref(field), ^token))}
    )
    |> Ash.Changeset.after_action(fn _changeset, user ->
      if Talkjs.configured?(),
        do:
          PushNotifications
          |> Ash.get!(user.id, authorize?: false)
          |> AshOban.run_trigger(:sync_talkjs)

      {:ok, user}
    end)
  end
end
