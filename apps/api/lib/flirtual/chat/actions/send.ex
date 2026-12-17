defmodule Flirtual.Chat.Actions.Send do
  @moduledoc """
  Sends a message (`send`) or a system message (`send_system`). The conversation is locked while
  the message takes its `seq`, and the push and email jobs are enqueued in the same
  transaction, so a message is never stored without them, nor they without it.
  """
  use Ash.Resource.Actions.Implementation

  import Ecto.Query

  alias Flirtual.Chat.Actions.Talkjs
  alias Flirtual.Chat.{Broadcast, Draft, Message, Participant, Sequence, Writer}
  alias Flirtual.{LegacyShortUUID, ObanWorkers, Repo}

  @impl true
  def run(%{action: %{name: :send_system}} = input, _options, _context) do
    %{conversation_id: conversation_id, text: text} = input.arguments

    {:ok, message} =
      Repo.transaction(fn ->
        Sequence.lock!(conversation_id)

        insert!(conversation_id, %{
          system: true,
          kind: input.arguments[:kind],
          text: text
        })
      end)

    Broadcast.message(message)
    {:ok, message}
  end

  def run(input, _options, %{actor: actor}) do
    if Flirtual.Chat.enabled?(),
      do: send_builtin(input, actor),
      else: send_talkjs(input, actor)
  end

  defp send_talkjs(input, actor) do
    with :ok <- Writer.spend(actor, :send),
         {:ok, text} <- Draft.text(input.arguments[:text]),
         do: Talkjs.send_message(actor, input.arguments.conversation_id, text)
  end

  defp send_builtin(input, actor) do
    conversation_id = input.arguments.conversation_id

    with :ok <- Writer.spend(actor, :send),
         {:ok, draft} <- Draft.parse(input.arguments),
         {:ok, reply_to} <- reply_target(conversation_id, input.arguments[:reply_to_id]) do
      other_ids = other_ids(conversation_id, actor.id)
      viewing = Enum.filter(other_ids, &Broadcast.viewing?(conversation_id, &1))

      {:ok, result} =
        Repo.transaction(fn ->
          Sequence.lock!(conversation_id)

          case sent(conversation_id, actor.id, draft.client_id) do
            %Message{} = message ->
              {:already_sent, message}

            nil ->
              message =
                insert!(conversation_id, %{
                  sender_id: actor.id,
                  text: draft.text,
                  client_id: draft.client_id,
                  gif_width: draft.gif_width,
                  gif_height: draft.gif_height,
                  reply_to_id: reply_to && reply_to.id
                })

              Enum.each(other_ids -- viewing, &enqueue_notifications!(message, &1, draft))
              {:sent, message}
          end
        end)

      case result do
        {:already_sent, message} ->
          {:ok, message}

        {:sent, message} ->
          Broadcast.message(message)
          Broadcast.conversation(actor.id, conversation_id, false)

          Enum.each(
            other_ids,
            &Broadcast.conversation(&1, conversation_id, actor.status == :visible)
          )

          {:ok, message}
      end
    end
  end

  @doc """
  Stores a message under the next `seq` of its conversation, which the caller has locked, and
  updates everyone's read state: the sender has read it, everyone else has one more unread.
  """
  def insert!(conversation_id, attributes) do
    id = LegacyShortUUID.generate()
    seq = Sequence.next!(conversation_id, last_message_id: id)

    message =
      Message
      |> Ash.Changeset.for_create(
        :insert,
        Map.merge(attributes, %{
          id: id,
          conversation_id: conversation_id,
          seq: seq,
          version: seq
        }),
        authorize?: false
      )
      |> Ash.create!(load: [:text, :reactions, :reply_to])

    record_read_state!(message)
    message
  end

  defp record_read_state!(%Message{sender_id: nil} = message) do
    message
    |> participants()
    |> Repo.update_all(set: [active_at: message.created_at], inc: [unread_count: 1])
  end

  defp record_read_state!(%Message{sender_id: sender_id, seq: seq} = message) do
    message
    |> participants()
    |> update([participant],
      set: [
        active_at: ^message.created_at,
        unread_count:
          fragment(
            "CASE WHEN ? THEN 0 ELSE ? + 1 END",
            participant.user_id == ^sender_id,
            participant.unread_count
          ),
        last_read_seq:
          fragment(
            "CASE WHEN ? THEN ? ELSE ? END",
            participant.user_id == ^sender_id,
            ^seq,
            participant.last_read_seq
          )
      ]
    )
    |> Repo.update_all([])
  end

  defp participants(%Message{conversation_id: conversation_id}),
    do: where(Participant, [participant], participant.conversation_id == ^conversation_id)

  defp enqueue_notifications!(%Message{} = message, recipient_id, %Draft{} = draft) do
    {:ok, _} =
      %{
        "message_id" => message.id,
        "recipient_id" => recipient_id,
        "gif_preview" => draft.gif_preview
      }
      |> ObanWorkers.ChatPush.new()
      |> Oban.insert()

    {:ok, _} =
      %{"conversation_id" => message.conversation_id, "recipient_id" => recipient_id}
      |> ObanWorkers.ChatEmail.new(schedule_in: ObanWorkers.ChatEmail.delay())
      |> Oban.insert()
  end

  defp other_ids(conversation_id, user_id) do
    Participant
    |> where([participant], participant.conversation_id == ^conversation_id)
    |> where([participant], participant.user_id != ^user_id and is_nil(participant.left_at))
    |> select([participant], participant.user_id)
    |> Repo.all()
  end

  defp sent(_conversation_id, _sender_id, nil), do: nil

  defp sent(conversation_id, sender_id, client_id) do
    Message
    |> where(conversation_id: ^conversation_id, sender_id: ^sender_id, client_id: ^client_id)
    |> Repo.one()
    |> then(&(&1 && Ash.load!(&1, [:text, :reactions, :reply_to], authorize?: false)))
  end

  defp reply_target(_conversation_id, nil), do: {:ok, nil}

  defp reply_target(conversation_id, reply_to_id) do
    case Flirtual.Chat.Actions.Revise.find(conversation_id, reply_to_id) do
      %Message{deleted_at: nil, system: false} = message -> {:ok, message}
      _ -> Writer.error(:message_not_found)
    end
  end
end
