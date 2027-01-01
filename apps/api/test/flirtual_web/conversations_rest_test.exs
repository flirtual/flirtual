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

        {"GET", ["v1", "app", "conversations", "with-friend", "messages"]} ->
          conn = fetch_query_params(conn)
          send(test, {:talkjs_query, conn.query_params})

          Req.Test.json(conn, %{
            "data" => talkjs_messages(actor, friend, conn.query_params["startingAfter"])
          })

        {"POST", ["v1", "app", "conversations", id, "messages"]} ->
          {:ok, body, conn} = read_body(conn)
          send(test, {:talkjs_messages, id, Jason.decode!(body)})
          Req.Test.json(conn, %{})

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

  # A full page, newest first as TalkJS answers: the match message, then the friend's, then
  # the actor's latest; nothing before the oldest.
  defp talkjs_messages(actor, friend, nil) do
    for n <- 30..1//-1 do
      {sender, type, text} =
        case n do
          1 -> {nil, "SystemMessage", Chat.match_message()}
          30 -> {talkjs_id(actor), "UserMessage", "see example.com and vrchat.com"}
          _ -> {talkjs_id(friend), "UserMessage", "message #{n}"}
        end

      %{
        "id" => "m#{n}",
        "text" => text,
        "senderId" => sender,
        "readBy" => [],
        "type" => type,
        "createdAt" => @created_at + n
      }
    end
  end

  defp talkjs_messages(_actor, _friend, "m1"), do: []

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

  # Catches: matches nobody has written to mixed in with conversations, a page that stops at
  # TalkJS's first one, or a next page that repeats or skips someone.
  test "lists matches and conversations apart, across TalkJS's own pages", %{
    actor: actor,
    friend: friend
  } do
    # Newest first: 150 matches nobody has written to, then 12 conversations.
    all =
      for n <- 162..1//-1 do
        text = if n > 12, do: Chat.match_message(), else: "message #{n}"
        type = if n > 12, do: "SystemMessage", else: "UserMessage"

        "c#{n}"
        |> conversation([actor, friend], text)
        |> put_in(["lastMessage", "type"], type)
        |> put_in(["lastMessage", "createdAt"], @created_at + n)
      end

    test = self()

    Req.Test.stub(Talkjs, fn conn ->
      query = fetch_query_params(conn).query_params
      send(test, {:asked_for, query["limit"]})
      before = String.to_integer(query["lastMessageBefore"] || "#{@created_at + 1000}")

      Req.Test.json(conn, %{
        "data" =>
          all
          |> Enum.filter(&(&1["lastMessage"]["createdAt"] < before))
          |> Enum.take(String.to_integer(query["limit"]))
      })
    end)

    page = fn query ->
      body =
        actor
        |> request(:get, "/v2/conversations?" <> URI.encode_query(query))
        |> json_response(200)

      {Enum.map(body["results"], & &1["id"]), body["next"]}
    end

    {first, next} = page.(%{started: true})
    assert first == ~w(c12 c11 c10 c9 c8 c7 c6 c5 c4 c3)
    assert asked_for() == ["30", "100", "100"]
    assert page.(%{started: true, cursor: next}) == {["c2", "c1"], nil}
    assert asked_for() == ["30"]

    {first, next} = page.(%{started: false})
    assert first == ~w(c162 c161 c160 c159 c158 c157 c156 c155 c154 c153)
    assert asked_for() == ["30"]
    assert {["c152" | _], _} = page.(%{started: false, cursor: next})
  end

  # Catches: a conversation read by someone who isn't in it.
  test "only someone in a conversation reads it", %{actor: actor, stranger: stranger} do
    assert {request(actor, :get, "/v2/conversations/with-friend").status,
            request(stranger, :get, "/v2/conversations/with-friend").status} == {200, 404}
  end

  # Catches: an admin let in by a report nobody has open between the pair, anyone but an
  # admin let in at all, or the report's conversation id naming some other conversation than
  # the one observed.
  test "an admin observes the conversation of an open report", %{
    actor: actor,
    friend: friend,
    stranger: stranger
  } do
    admin = user!(tags: [:admin])

    [open, reviewed] =
      for {user, reviewed_at} <- [{friend, nil}, {actor, DateTime.utc_now(:second)}] do
        Ash.Seed.seed!(Flirtual.Moderation.Report, %{
          user_id: user.id,
          target_id: stranger.id,
          reason_id: "spam",
          status: if(reviewed_at, do: :reviewed, else: :open),
          reviewed_at: reviewed_at
        })
      end

    observe = fn user, report ->
      Oban.Testing.with_testing_mode(:manual, fn ->
        request(user, :put, "/v2/moderation/reports/#{report.id}/observer").status
      end)
    end

    assert {observe.(actor, open), observe.(admin, reviewed), observe.(admin, open)} ==
             {403, 403, 204}

    %{conversation_id: conversation_id} =
      Ash.load!(open, :conversation_id, authorize?: false)

    added = for {:talkjs, "PUT", path} <- drain(), do: path
    assert added == ["/v1/app/conversations/#{conversation_id}/participants/#{talkjs_id(admin)}"]
  end

  # Catches: a report between two people who never matched, so have no conversation, answered
  # with a server error.
  test "an open report without a conversation has none to observe", %{
    friend: friend,
    stranger: stranger
  } do
    report =
      Ash.Seed.seed!(Flirtual.Moderation.Report, %{
        user_id: friend.id,
        target_id: stranger.id,
        reason_id: "spam",
        status: :open
      })

    Req.Test.stub(Talkjs, fn conn ->
      Req.Test.json(%{conn | status: 404}, %{"errorCode" => "CONVERSATION_NOT_FOUND"})
    end)

    Oban.Testing.with_testing_mode(:manual, fn ->
      assert request(
               user!(tags: [:admin]),
               :put,
               "/v2/moderation/reports/#{report.id}/observer"
             ).status == 404
    end)
  end

  # Catches: a notification reply refused because the built-in chat holds no conversation, or
  # posted somewhere other than TalkJS, as someone other than the actor.
  test "a reply goes to TalkJS from someone in the conversation, by either path", %{
    actor: actor
  } do
    for path <- ["/v2", "/v1"] do
      assert request(actor, :post, "#{path}/conversations/with-friend/messages", %{
               "text" => "  hi  "
             }).status == 204

      assert_received {:talkjs_messages, "with-friend",
                       [%{"text" => "hi", "sender" => sender, "type" => "UserMessage"}]}

      assert sender == talkjs_id(actor)
    end
  end

  # Catches: a reply let through from someone not in the conversation, or to someone the
  # sender can no longer read.
  test "a reply needs someone in the conversation who can still read the other", %{
    actor: actor,
    stranger: stranger
  } do
    send_reply = fn user, id ->
      request(user, :post, "/v2/conversations/#{id}/messages", %{"text" => "hi"}).status
    end

    assert {send_reply.(stranger, "with-friend"), send_reply.(actor, "with-hidden"),
            send_reply.(actor, "missing")} == {403, 403, 403}

    refute_received {:talkjs_messages, _, _}
  end

  # Catches: no way to read a conversation's messages over HTTP on TalkJS, a page out of order,
  # a link unmasked, or the next page asked of TalkJS by user rather than by conversation.
  test "lists a conversation's messages from TalkJS, a page at a time", %{
    actor: actor,
    friend: friend
  } do
    first = actor |> request(:get, "/v2/conversations/with-friend/messages") |> json_response(200)

    assert %{"messages" => messages, "next" => "m1"} = first
    assert length(messages) == 30

    assert {List.first(messages), Enum.at(messages, 1), List.last(messages)} ==
             {%{
                "id" => "m1",
                "system" => true,
                "kind" => "match",
                "masked_text" => Chat.match_message(),
                "links" => [],
                "created_at" => "2025-12-01T00:00:00.001000Z"
              },
              %{
                "id" => "m2",
                "sender_id" => friend.id,
                "system" => false,
                "masked_text" => "message 2",
                "links" => [],
                "created_at" => "2025-12-01T00:00:00.002000Z"
              },
              %{
                "id" => "m30",
                "sender_id" => actor.id,
                "system" => false,
                "masked_text" => "see (Unknown link blocked) and vrchat.com",
                "links" => [%{"start" => 31, "length" => 10}],
                "created_at" => "2025-12-01T00:00:00.030000Z"
              }}

    assert actor
           |> request(:get, "/v2/conversations/with-friend/messages?cursor=m1")
           |> json_response(200) == %{"messages" => []}

    assert [%{"limit" => "30"}, %{"limit" => "30", "startingAfter" => "m1"}] =
             for({:talkjs_query, query} <- drain(), do: query)
  end

  # Catches: messages read by someone who isn't in the conversation, or with someone they
  # can no longer read.
  test "only someone in a conversation lists its messages", %{
    actor: actor,
    stranger: stranger
  } do
    assert {request(stranger, :get, "/v2/conversations/with-friend/messages").status,
            request(actor, :get, "/v2/conversations/with-hidden/messages").status} == {403, 403}
  end

  # Catches: marking a conversation read refused, or not passed on, while TalkJS holds it.
  test "marks a conversation read on TalkJS for someone in it", %{
    actor: actor,
    stranger: stranger
  } do
    assert {request(actor, :put, "/v2/conversations/with-friend/read", %{}).status,
            request(stranger, :put, "/v2/conversations/with-friend/read", %{}).status} ==
             {204, 403}

    assert for({:talkjs, "POST", path} <- drain(), do: path) == [
             "/v1/app/conversations/with-friend/readBy/#{talkjs_id(actor)}"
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

    # Catches: a page of messages out of order, a cursor that skips or repeats one, a link
    # unmasked for someone in it, or masked for an admin observing it.
    test "lists a conversation's messages a page at a time", %{actor: actor, friend: friend} do
      Oban.Testing.with_testing_mode(:manual, fn ->
        for n <- 2..31 do
          {:ok, _} =
            Chat.send_message("with-friend", %{text: "message #{n}"},
              actor: if(rem(n, 2) == 0, do: friend, else: actor)
            )
        end
      end)

      first =
        actor |> request(:get, "/v2/conversations/with-friend/messages") |> json_response(200)

      assert Enum.map(first["messages"], & &1["masked_text"]) ==
               Enum.map(2..31, &"message #{&1}")

      second =
        actor
        |> request(:get, "/v2/conversations/with-friend/messages?cursor=#{first["next"]}")
        |> json_response(200)

      assert %{"messages" => [oldest]} = second
      refute Map.has_key?(second, "next")

      assert Map.drop(oldest, ["id", "created_at"]) == %{
               "sender_id" => actor.id,
               "system" => false,
               "masked_text" => "see (Unknown link blocked)",
               "links" => []
             }

      admin = user!(tags: [:admin])

      Ash.Seed.seed!(Flirtual.Moderation.Report, %{
        user_id: friend.id,
        target_id: actor.id,
        reason_id: "spam",
        status: :open
      })

      observed =
        admin
        |> request(:get, "/v2/conversations/with-friend/messages?cursor=#{first["next"]}")
        |> json_response(200)

      assert [%{"masked_text" => "see example.com"}] = observed["messages"]
    end

    # Catches: a cursor the API never gave read as the first page.
    test "refuses a cursor it didn't give", %{actor: actor} do
      assert request(actor, :get, "/v2/conversations?cursor=later").status == 400
    end
  end

  defp asked_for, do: for({:asked_for, limit} <- drain(), do: limit)

  defp drain do
    receive do
      message -> [message | drain()]
    after
      0 -> []
    end
  end
end
