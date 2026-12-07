defmodule FlirtualWeb.ChatRestTest do
  @moduledoc "Sending a message over REST, as the iOS and Android notification replies do."
  use Flirtual.ChatCase, async: false

  import Phoenix.ConnTest
  import Plug.Conn

  require Ash.Query

  alias Flirtual.Chat.Message
  alias Flirtual.Test.Accounts

  @endpoint FlirtualWeb.Endpoint

  # Catches: a reply from a notification lost because the route is gone or answers without
  # storing it.
  test "someone in the conversation replies to it", %{sender: sender} do
    assert post_message(sender, "on my way").status in [200, 201]

    assert [%Message{text: "on my way"}] =
             Message
             |> Ash.Query.filter(conversation_id == "chattest")
             |> Ash.read!(authorize?: false)
  end

  # Catches: anyone signed in posting into a conversation they aren't in.
  test "someone outside it is refused", %{} do
    outsider = insert_user("outsider")

    assert post_message(outsider, "hi").status == 403

    assert Message
           |> Ash.Query.filter(conversation_id == "chattest")
           |> Ash.read!(authorize?: false) == []
  end

  defp post_message(user, text) do
    session = Accounts.session!(user)

    Oban.Testing.with_testing_mode(:manual, fn ->
      build_conn()
      |> init_test_session(user_token: session.token)
      |> put_req_header("accept", "application/json")
      |> put_req_header("content-type", "application/json")
      |> post(
        "/v2/conversations/chattest/messages",
        Jason.encode!(%{text: text, client_id: Ecto.UUID.generate()})
      )
    end)
  end
end
