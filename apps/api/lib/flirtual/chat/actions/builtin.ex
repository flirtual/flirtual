defmodule Flirtual.Chat.Actions.Builtin do
  @moduledoc """
  `Flirtual.Chat.ConversationSummary`'s actions on the built-in chat, through its own
  resources with the actor, so `Flirtual.Chat.Checks.Reachable` still decides what they reach.
  A list's cursor is the offset of its next page.
  """
  alias Ash.Error.Action.InvalidArgument
  alias Flirtual.Chat
  alias Flirtual.Chat.{Conversation, ConversationSummary, Links, Message}

  @page_size 10
  @load [:user_id, :participant_ids, :unread, last_message: [:masked_text]]

  def list(actor, cursor, started) do
    with {:ok, offset} <- offset(cursor),
         {:ok, page} <-
           Chat.list_conversations(
             %{started: started},
             actor: actor,
             page: [limit: @page_size, offset: offset],
             load: @load
           ) do
      {:ok,
       %{
         results: Enum.map(page.results, &render/1),
         next: if(page.more?, do: Integer.to_string(offset + @page_size))
       }}
    end
  end

  def get(actor, conversation_id) do
    with {:ok, conversation} <-
           Chat.get_conversation(conversation_id, actor: actor, load: @load),
         do: {:ok, render(conversation)}
  end

  def messages(actor, conversation_id, cursor) do
    with {:ok, before} <- before(cursor),
         {:ok, conversation} <-
           Chat.get_conversation(conversation_id, actor: actor, load: [:role]),
         {:ok, %{messages: messages, more: more}} <-
           Chat.list_messages(conversation_id, %{before: before}, actor: actor) do
      {:ok,
       %{
         messages: Enum.map(messages, &render_message(&1, conversation.role == :observer)),
         next: if(more and messages != [], do: Integer.to_string(hd(messages).seq))
       }}
    end
  end

  def mark_all_read(actor), do: Chat.mark_conversations_read(actor: actor)

  def observe(actor, user_id, target_id),
    do: Chat.observe_conversation(user_id, target_id, actor: actor)

  defp before(nil), do: {:ok, nil}

  defp before(cursor) do
    case Integer.parse(cursor) do
      {seq, ""} when seq > 0 -> {:ok, seq}
      _ -> {:error, InvalidArgument.exception(field: :cursor, message: "is not a cursor")}
    end
  end

  defp render_message(%Message{} = message, unmasked?) do
    {text, links} = Links.render(message.text, unmasked: unmasked?)

    %{
      id: message.id,
      sender_id: message.sender_id,
      system: message.system,
      kind: message.kind,
      masked_text: text,
      links: links,
      created_at: message.created_at
    }
  end

  defp offset(nil), do: {:ok, 0}

  defp offset(cursor) do
    case Integer.parse(cursor) do
      {offset, ""} when offset >= 0 -> {:ok, offset}
      _ -> {:error, InvalidArgument.exception(field: :cursor, message: "is not a cursor")}
    end
  end

  defp render(%Conversation{} = conversation) do
    %ConversationSummary{
      id: conversation.id,
      kind: conversation.kind,
      user_id: conversation.user_id,
      participant_ids: conversation.participant_ids,
      unread: conversation.unread,
      created_at: conversation.created_at,
      last_message:
        conversation.last_message &&
          Map.take(conversation.last_message, [
            :id,
            :masked_text,
            :sender_id,
            :system,
            :kind,
            :created_at
          ])
    }
  end
end
