defmodule Flirtual.Chat.Actions.Revise do
  @moduledoc """
  Edits (`edit`) or deletes (`delete`) the actor's own message. Either takes the next `seq` as
  the message's `version`; a deleted message keeps its place as an empty tombstone, and stops
  counting as unread for whoever hadn't read it.
  """
  use Ash.Resource.Actions.Implementation

  import Ecto.Query

  alias Flirtual.Chat.{Broadcast, Conversation, Draft, Message, Participant, Reaction}
  alias Flirtual.Chat.{Sequence, Writer}
  alias Flirtual.{LegacyShortUUID, Repo}

  @impl true
  def run(input, _options, %{actor: actor}) do
    %{conversation_id: conversation_id, id: message_id} = input.arguments

    with :ok <- Writer.spend(actor, :action),
         {:ok, change} <- change(input) do
      result =
        Repo.transaction(fn ->
          Sequence.lock!(conversation_id)

          case find(conversation_id, message_id) do
            %Message{deleted_at: nil, system: false, sender_id: sender_id} = message
            when sender_id == actor.id ->
              apply_change(change, message, actor)

            _ ->
              Repo.rollback(:message_not_found)
          end
        end)

      case result do
        {:ok, {:unchanged, message}} ->
          {:ok, message}

        {:ok, {:changed, message}} ->
          Broadcast.message(message)

          conversation_id
          |> participant_ids()
          |> Enum.each(&Broadcast.conversation(&1, conversation_id))

          {:ok, message}

        {:error, reason} ->
          Writer.error(reason)
      end
    end
  end

  defp change(%{action: %{name: :edit}, arguments: arguments}) do
    with {:ok, text} <- Draft.text(arguments[:text]), do: {:ok, {:edit, text}}
  end

  defp change(%{action: %{name: :delete}}), do: {:ok, :delete}

  defp apply_change({:edit, text}, %Message{text: text} = message, _actor),
    do: {:unchanged, message}

  defp apply_change({:edit, text}, %Message{} = message, _actor),
    do: {:changed, touch!(message, %{text: text, edited_at: DateTime.utc_now()})}

  defp apply_change(:delete, %Message{conversation_id: conversation_id} = message, actor) do
    Reaction |> where(message_id: ^message.id) |> Repo.delete_all()

    message =
      touch!(message, %{text: "", gif_width: nil, gif_height: nil, deleted_at: DateTime.utc_now()})

    Participant
    |> where([participant], participant.conversation_id == ^conversation_id)
    |> where([participant], participant.last_read_seq < ^message.seq)
    |> where([participant], participant.unread_count > 0)
    |> where([participant], participant.user_id != ^actor.id)
    |> Repo.update_all(inc: [unread_count: -1])

    last_message_id =
      Message
      |> where([message], message.conversation_id == ^conversation_id)
      |> where([message], is_nil(message.deleted_at))
      |> order_by([message], desc: message.seq)
      |> limit(1)
      |> select([message], message.id)
      |> Repo.one()

    Conversation
    |> where(id: ^conversation_id)
    |> Repo.update_all(set: [last_message_id: last_message_id])

    {:changed, message}
  end

  @doc "Records a change to a message under its conversation's next `seq`, which it bumps."
  def touch!(%Message{} = message, changes) do
    version = Sequence.next!(message.conversation_id)

    message
    |> Ash.Changeset.for_update(:revise, Map.put(changes, :version, version), authorize?: false)
    |> Ash.update!()
    |> Ash.load!([:text, :reactions, :reply_to], authorize?: false, reuse_values?: false)
  end

  @doc "A message of the conversation by id, loaded for rendering, or nil."
  def find(conversation_id, message_id) do
    with {:ok, message_id} when is_binary(message_id) <-
           Ash.Type.cast_input(LegacyShortUUID, message_id),
         %Message{} = message <-
           Message
           |> where(conversation_id: ^conversation_id, id: ^message_id)
           |> Repo.one() do
      Ash.load!(message, [:text, :reactions, :reply_to], authorize?: false)
    else
      _ -> nil
    end
  end

  defp participant_ids(conversation_id) do
    Participant
    |> where([participant], participant.conversation_id == ^conversation_id)
    |> where([participant], is_nil(participant.left_at))
    |> select([participant], participant.user_id)
    |> Repo.all()
  end
end
