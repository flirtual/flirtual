defmodule Flirtual.Accounts.Changes.AddPushToken do
  @moduledoc """
  Adds the `token` argument to the user's push tokens of its `type` (`apns` or `fcm`), unless
  they have it. A token a banned user had is flagged (`Flirtual.Hash.check_hash/3`), and TalkJS
  gets it while their message notifications are on, once the transaction is over.
  """
  use Ash.Resource.Change

  alias Flirtual.{Hash, Talkjs, Users}

  @impl true
  def change(changeset, _options, _context) do
    type = Ash.Changeset.get_argument(changeset, :type)
    token = Ash.Changeset.get_argument(changeset, :token)
    field = :"#{type}_tokens"
    tokens = Map.fetch!(changeset.data, field)

    if token in tokens do
      changeset
    else
      changeset
      |> Ash.Changeset.force_change_attribute(field, tokens ++ [token])
      |> Ash.Changeset.after_transaction(fn
        _changeset, {:ok, user} ->
          with :ok <- Hash.check_hash(user.id, "#{String.upcase(to_string(type))} token", token),
               {:ok, _} <- talkjs(Users.get(user.id), type, token),
               do: {:ok, user}

        _changeset, error ->
          error
      end)
    end
  end

  defp talkjs(user, type, token) do
    if user.preferences.push_notifications.messages,
      do: Talkjs.add_push_token(user, type, token),
      else: {:ok, nil}
  end
end
