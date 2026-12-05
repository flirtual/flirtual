defmodule Flirtual.Chat.Broadcast do
  @moduledoc """
  What the chat tells open clients, over `FlirtualWeb.Endpoint`. Called once a change has
  committed, so a client never hears of something it can't then read.

  - `conversation:<id>` carries `message` (a new or changed message) and `closed`.
  - `user:<id>` carries `conversation` (its unread state changed, or it opened or closed).
  - `viewing:<id>` holds the presence of whoever has the conversation on screen; no client can
    join it, so a match never learns who is reading.
  """

  alias Flirtual.Chat
  alias Flirtual.Chat.Message

  def conversation_topic(conversation_id), do: "conversation:" <> conversation_id
  def viewing_topic(conversation_id), do: "viewing:" <> conversation_id
  def user_topic(user_id), do: "user:" <> user_id
  def socket_id(user_id), do: "chat:" <> user_id

  def message(%Message{} = message) do
    FlirtualWeb.Endpoint.broadcast(conversation_topic(message.conversation_id), "message", %{
      message: message
    })
  end

  @doc "Tells someone a conversation changed, with whether it is unread for them now."
  def conversation(user_id, conversation_id) do
    unread =
      Chat.list_unread!(user_id,
        query: [filter: [conversation_id: conversation_id]],
        authorize?: false
      ) != []

    conversation(user_id, conversation_id, unread)
  end

  def conversation(user_id, conversation_id, unread) do
    FlirtualWeb.Endpoint.broadcast(user_topic(user_id), "conversation", %{
      id: conversation_id,
      unread: unread
    })
  end

  def closed(conversation_id),
    do: FlirtualWeb.Endpoint.broadcast(conversation_topic(conversation_id), "closed", %{})

  def disconnect(user_id),
    do: FlirtualWeb.Endpoint.broadcast(socket_id(user_id), "disconnect", %{})

  @doc "Whether someone has the conversation on screen right now."
  def viewing?(conversation_id, user_id),
    do: FlirtualWeb.Presence.get_by_key(viewing_topic(conversation_id), user_id) != []
end
