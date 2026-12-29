defmodule Flirtual.Chat.Actions.Talkjs do
  @moduledoc """
  `Flirtual.Chat.ConversationSummary`'s actions, and sending a message, on TalkJS, through
  `Flirtual.Conversation` and `Flirtual.Talkjs`. A conversation is the actor's when they take
  part in it and can still read whoever they're with, as a `Flirtual.Accounts.User`; anything
  else is not found.
  """
  require Ash.Query

  alias Ash.Error.Query.NotFound
  alias Flirtual.{Accounts, Conversation, LegacyShortUUID, Moderation, ObanWorkers, Talkjs}
  alias Flirtual.Chat.{ConversationSummary, Links}
  alias Flirtual.Errors.Failed

  @page_size 30

  def list(actor, cursor, started) do
    with {:ok, {conversations, next}} <- upstream(Conversation.list(actor.id, cursor, started)) do
      {:ok, %{results: readable(conversations, actor), next: next}}
    end
  end

  def get(actor, conversation_id) do
    with {:ok, conversation} <- upstream(Conversation.get(conversation_id)),
         [conversation] <- readable([conversation], actor) do
      {:ok, conversation}
    else
      [] -> not_found()
      error -> error
    end
  end

  def mark_all_read(actor) do
    with {:ok, _} <- Talkjs.mark_conversations_read(actor.id),
         do: :ok
  end

  def messages(_actor, conversation_id, cursor) do
    with {:ok, messages} <- upstream(Conversation.list_messages(conversation_id, cursor)) do
      {:ok,
       %{
         messages: messages |> Enum.reverse() |> Enum.map(&render_message/1),
         next: if(length(messages) == @page_size, do: List.last(messages).id)
       }}
    end
  end

  def mark_read(actor, conversation_id) do
    with {:ok, _} <- upstream(Talkjs.mark_conversation_read(conversation_id, actor.id)),
         do: :ok
  end

  def send_message(actor, conversation_id, text) do
    with {:ok, _} <-
           upstream(
             Talkjs.create_messages(conversation_id, [
               %{
                 "text" => text,
                 "sender" => LegacyShortUUID.decode!(actor.id),
                 "type" => "UserMessage"
               }
             ])
           ),
         do: {:ok, nil}
  end

  def observe(actor, user_id, target_id) do
    conversation_id = Talkjs.new_conversation_id(user_id, target_id)

    with true <- Moderation.Report.open?(user_id, target_id),
         {:ok, _} <-
           %{"conversation_id" => conversation_id, "user_id" => actor.id}
           |> ObanWorkers.Unobserve.new(schedule_in: 300)
           |> Oban.insert(),
         {:ok, _} <- upstream(Talkjs.add_participant(conversation_id, actor.id, true)) do
      :ok
    else
      false -> {:error, Failed.exception(status: 403, code: :missing_permission)}
      error -> error
    end
  end

  defp render_message(%Conversation.Message{} = message) do
    {text, links} = Links.render(message.content || "")

    %{
      id: message.id,
      sender_id: message.sender_id,
      system: message.system,
      kind: message.kind,
      masked_text: text,
      links: links,
      created_at: usec(message.created_at)
    }
  end

  defp not_found, do: {:error, NotFound.exception(resource: ConversationSummary)}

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
    %ConversationSummary{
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
