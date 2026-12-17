defmodule Flirtual.Chat.Actions.MarkRead do
  @moduledoc """
  Moves the actor's read position in a conversation (`mark_read`), up to `seq` or to the end,
  or to the end of every conversation (`mark_conversations_read`), counting again what stays unread.
  """
  use Ash.Resource.Actions.Implementation

  import Ecto.Query

  alias Flirtual.Chat.Actions.Talkjs
  alias Flirtual.Chat.{Broadcast, Conversation, Participant}
  alias Flirtual.Repo

  @impl true
  def run(%{action: %{name: :mark_conversations_read}}, _options, %{actor: actor}) do
    Participant
    |> where([participant], participant.user_id == ^actor.id and is_nil(participant.left_at))
    |> where([participant], participant.unread_count > 0)
    |> select([participant], participant.conversation_id)
    |> Repo.all()
    |> Enum.each(&mark_read(actor.id, &1, nil))
  end

  def run(%{arguments: arguments}, _options, %{actor: actor}) do
    if Flirtual.Chat.enabled?(),
      do: mark_read(actor.id, arguments.conversation_id, arguments[:seq]),
      else: Talkjs.mark_read(actor, arguments.conversation_id)
  end

  defp mark_read(user_id, conversation_id, seen) do
    {:ok, {count, _}} =
      Repo.transaction(fn ->
        seq =
          Conversation
          |> where(id: ^conversation_id)
          |> select([conversation], conversation.seq)
          |> lock("FOR SHARE")
          |> Repo.one() || 0

        position = if is_integer(seen), do: seen |> min(seq) |> max(0), else: seq

        Participant
        |> where([participant], participant.conversation_id == ^conversation_id)
        |> where([participant], participant.user_id == ^user_id)
        |> where(
          [participant],
          participant.unread_count > 0 or participant.last_read_seq < ^position
        )
        |> update([participant],
          set: [
            last_read_seq: fragment("GREATEST(?, ?)", participant.last_read_seq, ^position),
            unread_count:
              fragment(
                "(select count(*) from messages as message where message.conversation_id = ? and message.seq > greatest(?, ?) and message.deleted_at is null and message.sender_id is distinct from ?)",
                participant.conversation_id,
                participant.last_read_seq,
                ^position,
                participant.user_id
              )
          ]
        )
        |> Repo.update_all([])
      end)

    if count > 0, do: Broadcast.conversation(user_id, conversation_id)
    :ok
  end
end
