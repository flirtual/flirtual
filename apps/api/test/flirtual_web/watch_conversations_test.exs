defmodule FlirtualWeb.WatchConversationsTest do
  @moduledoc """
  The `/v1/conversations` routes kept for the watch answer in the shape `Watch/API.swift`
  decodes (`ConversationList`, `Conversation`, `Message`, and `Empty` for writes), from the
  built-in chat. Keys are snake_case; the watch converts them.
  """
  use Flirtual.ChatCase, async: false

  alias Flirtual.Chat.{Conversation, Message, Participant}
  alias Flirtual.Repo
  alias FlirtualWeb.ConversationController

  defp call(action, user, params) do
    conn =
      Plug.Test.conn(:get, "/v1/conversations")
      |> Plug.Conn.assign(:session, %{user: user, user_id: user.id})

    %Plug.Conn{status: 200, resp_body: body} =
      Oban.Testing.with_testing_mode(:manual, fn ->
        apply(ConversationController, action, [conn, params])
      end)

    Jason.decode!(body)
  end

  defp time(%DateTime{} = time), do: DateTime.to_iso8601(time)

  test "the watch's four routes answer in the shapes it decodes", %{
    sender: sender,
    recipient: recipient
  } do
    {:ok, message} = send_message(sender, @conversation, %{text: "go to evil.com"})
    conversation = Repo.get(Conversation, @conversation)
    message = Repo.get(Message, message.id)

    assert call(:list, recipient, %{}) == %{
             "data" => [
               %{
                 "id" => "chattest",
                 "kind" => "love",
                 "user_id" => sender.id,
                 "is_unread" => true,
                 "created_at" => time(conversation.created_at),
                 "last_message" => %{
                   "id" => message.id,
                   "content" => "go to (Unknown link blocked)",
                   "sender_id" => sender.id,
                   "viewed" => false,
                   "system" => false,
                   "created_at" => time(message.created_at)
                 }
               }
             ],
             "metadata" => %{}
           }

    assert call(:list_messages, recipient, %{"conversation_id" => "chattest"}) == [
             %{
               "id" => message.id,
               "content" => "go to (Unknown link blocked)",
               "sender_id" => sender.id,
               "viewed" => false,
               "system" => false,
               "created_at" => time(message.created_at)
             }
           ]

    assert %{"text" => "hi"} =
             call(:send_message, recipient, %{"conversation_id" => "chattest", "text" => "hi"})

    assert call(:mark_conversation_read, sender, %{"conversation_id" => "chattest"}) == %{
             "success" => true
           }

    assert %Participant{unread_count: 0, last_read_seq: 2} =
             Repo.get_by(Participant, conversation_id: "chattest", user_id: sender.id)
  end
end
