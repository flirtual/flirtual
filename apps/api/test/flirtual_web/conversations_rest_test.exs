defmodule FlirtualWeb.ConversationsRestTest do
  @moduledoc """
  Conversations over HTTP as the app calls them, held by TalkJS or the built-in chat. TalkJS
  answers from a `Req.Test` stub holding the conversations below, and tells the test what it
  was asked to change.
  """
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts, only: [session!: 1, user!: 1]
  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Chat, LegacyShortUUID, Repo, Talkjs}

  @endpoint FlirtualWeb.Endpoint
  @created_at 1_764_547_200_000

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})

    config = Application.get_env(:flirtual, Talkjs)
    on_exit(fn -> Application.put_env(:flirtual, Talkjs, config) end)

    Application.put_env(:flirtual, Talkjs,
      app_id: "app",
      access_token: "secret",
      req_options: [plug: {Req.Test, Talkjs}]
    )

    actor = user!(status: :visible)
    friend = user!(status: :visible)
    hidden = user!(status: :registered)
    stranger = user!(status: :visible)

    conversations = %{
      "with-friend" => conversation("with-friend", [actor, friend], "see example.com"),
      "with-hidden" => conversation("with-hidden", [actor, hidden], nil),
      "between-others" => conversation("between-others", [friend, stranger], nil)
    }

    test = self()

    Req.Test.stub(Talkjs, fn conn ->
      send(test, {:talkjs, conn.method, conn.request_path})

      case {conn.method, String.split(conn.request_path, "/", trim: true)} do
        {"GET", ["v1", "app", "users", _, "conversations"]} ->
          Req.Test.json(conn, %{
            "data" => Map.values(Map.take(conversations, ["with-friend", "with-hidden"]))
          })

        {"GET", ["v1", "app", "conversations", id]} ->
          case conversations[id] do
            nil ->
              Req.Test.json(%{conn | status: 404}, %{"errorCode" => "CONVERSATION_NOT_FOUND"})

            conversation ->
              Req.Test.json(conn, conversation)
          end

        _ ->
          Req.Test.json(conn, %{})
      end
    end)

    %{actor: actor, friend: friend, stranger: stranger}
  end

  defp conversation(id, users, text) do
    %{
      "id" => id,
      "subject" => "❤️",
      "participants" => Map.new(users, &{talkjs_id(&1), %{"access" => "ReadWrite"}}),
      "isUnread" => true,
      "createdAt" => @created_at,
      "lastMessage" =>
        text &&
          %{
            "id" => "message",
            "text" => text,
            "senderId" => talkjs_id(hd(users)),
            "readBy" => [],
            "type" => "UserMessage",
            "createdAt" => @created_at
          }
    }
  end

  defp talkjs_id(user), do: LegacyShortUUID.decode!(user.id)

  defp request(user, method, path, body \\ nil) do
    build_conn()
    |> init_test_session(user_token: session!(user).token)
    |> put_req_header("content-type", "application/json")
    |> dispatch(@endpoint, method, path, body && Jason.encode!(body))
  end

  # Catches: a conversation listed with someone the actor can no longer read, the fields not
  # in the shape the built-in chat's conversations take, or a link in the preview unmasked.
  test "lists conversations with people the actor can still read", %{actor: actor, friend: friend} do
    body = actor |> request(:get, "/v2/conversations") |> json_response(200)

    # No `next`: one page holds them all.
    assert %{"results" => [conversation]} = body

    assert Map.update!(conversation, "participant_ids", &Enum.sort/1) == %{
             "id" => "with-friend",
             "kind" => "love",
             "user_id" => friend.id,
             "participant_ids" => Enum.sort([actor.id, friend.id]),
             "unread" => true,
             "created_at" => "2025-12-01T00:00:00.000000Z",
             "last_message" => %{
               "id" => "message",
               "masked_text" => "see (Unknown link blocked)",
               "sender_id" => actor.id,
               "system" => false,
               "kind" => nil,
               "created_at" => "2025-12-01T00:00:00.000000Z"
             }
           }
  end

  # Catches: a conversation read or left by someone who isn't in it, or leaving that takes
  # anyone but the actor out of it.
  test "only someone in a conversation reads or leaves it", %{actor: actor, stranger: stranger} do
    assert {request(actor, :get, "/v2/conversations/with-friend").status,
            request(stranger, :get, "/v2/conversations/with-friend").status,
            request(stranger, :delete, "/v2/conversations/with-friend").status,
            request(actor, :delete, "/v2/conversations/with-friend").status} ==
             {200, 404, 404, 204}

    removed = for {:talkjs, "DELETE", path} <- drain(), do: path
    assert removed == ["/v1/app/conversations/with-friend/participants/#{talkjs_id(actor)}"]
  end

  # Catches: an admin let in without an open report, or anyone but an admin let in at all.
  test "an admin observes while a report is open", %{
    actor: actor,
    friend: friend,
    stranger: stranger
  } do
    admin = user!(tags: [:admin])
    body = %{user_id: friend.id, target_id: stranger.id}

    refused = request(admin, :post, "/v2/conversations/observe", body).status

    Ash.Seed.seed!(Flirtual.Moderation.Report, %{
      user_id: friend.id,
      target_id: stranger.id,
      reason_id: "spam",
      status: :open
    })

    assert {refused, request(actor, :post, "/v2/conversations/observe", body).status,
            Oban.Testing.with_testing_mode(:manual, fn ->
              request(admin, :post, "/v2/conversations/observe", body).status
            end)} == {403, 403, 204}

    added = for {:talkjs, "PUT", path} <- drain(), do: path

    assert added == [
             "/v1/app/conversations/#{Talkjs.new_conversation_id(friend.id, stranger.id)}/participants/#{talkjs_id(admin)}"
           ]
  end

  describe "on the built-in chat" do
    setup %{actor: actor, friend: friend} do
      Application.put_env(:flirtual, Talkjs, [])
      open!(actor, friend, "with-friend")

      {:ok, _} =
        Oban.Testing.with_testing_mode(:manual, fn ->
          Chat.send_message(
            "with-friend",
            %{text: "see example.com", client_id: Ecto.UUID.generate()},
            actor: actor
          )
        end)

      :ok
    end

    defp open!(user, other, id) do
      {:ok, conversation} =
        Chat.open_conversation([user.id, other.id], :love, %{id: id, with_match_message: false})

      conversation
    end

    # Catches: the built-in chat's conversations not in the shape TalkJS's take, so a client
    # would have to tell the two apart, or a link in the preview unmasked.
    test "lists conversations in the shape TalkJS's take", %{actor: actor, friend: friend} do
      body = actor |> request(:get, "/v2/conversations") |> json_response(200)

      assert %{"results" => [conversation]} = body

      assert conversation
             |> Map.update!("participant_ids", &Enum.sort/1)
             |> Map.drop(["created_at"])
             |> update_in(["last_message"], &Map.drop(&1, ["id", "created_at"])) == %{
               "id" => "with-friend",
               "kind" => "love",
               "user_id" => friend.id,
               "participant_ids" => Enum.sort([actor.id, friend.id]),
               "unread" => false,
               "last_message" => %{
                 "masked_text" => "see (Unknown link blocked)",
                 "sender_id" => actor.id,
                 "system" => false,
                 "kind" => nil
               }
             }
    end

    # Catches: the next page's cursor skipping or repeating a conversation, or a last page
    # that still offers another.
    test "pages through every conversation by cursor", %{actor: actor} do
      ids = for i <- 1..10, do: open!(actor, user!(status: :visible), "other-#{i}").id

      first = actor |> request(:get, "/v2/conversations") |> json_response(200)

      second =
        actor |> request(:get, "/v2/conversations?cursor=#{first["next"]}") |> json_response(200)

      assert {Enum.sort(Enum.map(first["results"] ++ second["results"], & &1["id"])),
              second["next"]} == {Enum.sort(["with-friend" | ids]), nil}
    end

    # Catches: a cursor the API never gave read as the first page.
    test "refuses a cursor it didn't give", %{actor: actor} do
      assert request(actor, :get, "/v2/conversations?cursor=later").status == 400
    end
  end

  defp drain do
    receive do
      message -> [message | drain()]
    after
      0 -> []
    end
  end
end
