defmodule Flirtual.Chat.Actions.Talkjs do
  @moduledoc """
  `Flirtual.Chat.TalkjsConversation`'s actions, on TalkJS through `Flirtual.Conversation` and
  `Flirtual.Talkjs`. A conversation is the actor's when they take part in it and can still
  read whoever they're with, as a `Flirtual.Accounts.User`; anything else is not found.
  """
  require Ash.Query

  alias Ash.Error.Query.NotFound
  alias Flirtual.{Accounts, Chat, Conversation, Moderation, ObanWorkers, Talkjs}
  alias Flirtual.Chat.{Links, TalkjsConversation}
  alias Flirtual.Errors.Failed

  def list(actor, cursor) do
    with :ok <- talkjs(),
         {:ok, {conversations, metadata}} <- upstream(Conversation.list(actor.id, cursor)) do
      {:ok, %{results: readable(conversations, actor), next: metadata[:next]}}
    end
  end

  def get(actor, conversation_id) do
    with :ok <- talkjs(),
         {:ok, conversation} <- upstream(Conversation.get(conversation_id)),
         [conversation] <- readable([conversation], actor) do
      {:ok, conversation}
    else
      [] -> not_found()
      error -> error
    end
  end

  def leave(actor, conversation_id) do
    with {:ok, %TalkjsConversation{}} <- get(actor, conversation_id),
         {:ok, _} <- Talkjs.delete_participant(conversation_id, actor.id),
         do: :ok
  end

  def mark_all_read(actor) do
    with :ok <- talkjs(),
         {:ok, _} <- Talkjs.mark_conversations_read(actor.id),
         do: :ok
  end

  def observe(actor, user_id, target_id) do
    conversation_id = Talkjs.new_conversation_id(user_id, target_id)

    with :ok <- talkjs(),
         true <- Moderation.Report.open?(user_id, target_id),
         {:ok, _} <-
           %{"conversation_id" => conversation_id, "user_id" => actor.id}
           |> ObanWorkers.Unobserve.new(schedule_in: 300)
           |> Oban.insert(),
         {:ok, _} <- Talkjs.add_participant(conversation_id, actor.id, true) do
      :ok
    else
      false -> {:error, Failed.exception(status: 403, code: :missing_permission)}
      error -> error
    end
  end

  defp talkjs, do: if(Chat.enabled?(), do: not_found(), else: :ok)

  defp not_found, do: {:error, NotFound.exception(resource: TalkjsConversation)}

  defp upstream({:ok, _} = result), do: result
  defp upstream({:error, :not_found}), do: not_found()
  defp upstream({:error, _}), do: {:error, Failed.exception(status: 502, code: :upstream)}

  # The conversations the actor takes part in whose other person they can still read.
  defp readable(conversations, actor) do
    conversations = Enum.filter(conversations, &(actor.id in &1.participants))
    others = Enum.map(conversations, &other(&1, actor.id))

    readable_ids =
      Accounts.User
      |> Ash.Query.filter(id in ^Enum.reject(others, &is_nil/1))
      |> Ash.Query.select([:id])
      |> Ash.read!(actor: actor)
      |> MapSet.new(& &1.id)

    for conversation <- conversations,
        other(conversation, actor.id) in readable_ids,
        do: render(conversation, actor.id)
  end

  # TalkJS times are to the millisecond.
  defp usec(datetime), do: DateTime.add(datetime, 0, :microsecond)

  defp other(conversation, actor_id),
    do: Enum.find(conversation.participants, &(&1 != actor_id))

  defp render(conversation, actor_id) do
    %TalkjsConversation{
      id: conversation.id,
      kind: conversation.kind,
      user_id: other(conversation, actor_id),
      participant_ids: conversation.participants,
      unread: conversation.is_unread,
      created_at: usec(conversation.created_at),
      last_message:
        case conversation.last_message do
          %Conversation.Message{} = message ->
            %{
              id: message.id,
              masked_text: Links.mask(message.content || ""),
              sender_id: message.sender_id,
              system: message.system,
              kind: message.kind,
              created_at: usec(message.created_at)
            }

          nil ->
            nil
        end
    }
  end
end
