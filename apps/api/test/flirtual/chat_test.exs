defmodule Flirtual.ChatTest do
  use Flirtual.ChatCase, async: false

  import Ecto.Query
  import Phoenix.ChannelTest

  @endpoint FlirtualWeb.Endpoint

  alias Flirtual.{Chat, Repo, User}
  alias Flirtual.Chat.{Broadcast, Conversation, Participant, Render}
  alias Flirtual.User.Profile.LikesAndPasses
  alias Flirtual.User.Session

  defp state do
    conversation = Repo.get(Conversation, @conversation)

    participants =
      Participant
      |> where(conversation_id: @conversation)
      |> Repo.all()
      |> Map.new(&{&1.user_id, &1})

    {conversation, participants}
  end

  defp reason({:error, error}), do: Chat.Error.reason(error)

  defp history(attributes \\ %{}) do
    Chat.list_messages!(@conversation, attributes, authorize?: false)
  end

  test "a message advances the conversation and both read positions", context do
    %{sender: sender, recipient: recipient} = context

    assert {:ok, message} = send_message(sender)
    {conversation, participants} = state()

    assert message.seq == 1
    assert message.reactions == []
    assert message.reply_to == nil
    assert conversation.seq == 1
    assert conversation.last_message_id == message.id
    assert participants[sender.id].unread_count == 0
    assert participants[sender.id].last_read_seq == 1
    assert participants[recipient.id].unread_count == 1
    assert participants[recipient.id].last_read_seq == 0
  end

  test "each message adds to the recipient's unread count", %{
    sender: sender,
    recipient: recipient
  } do
    assert {:ok, _} = send_message(sender)
    assert {:ok, _} = send_message(sender)

    {_, participants} = state()
    assert participants[recipient.id].unread_count == 2
    assert participants[sender.id].last_read_seq == 2
  end

  test "replying clears the replier's unread count", %{sender: sender, recipient: recipient} do
    assert {:ok, _} = send_message(sender)
    assert {:ok, _} = send_message(recipient)

    {_, participants} = state()
    assert participants[recipient.id].unread_count == 0
    assert participants[sender.id].unread_count == 1
  end

  test "sending the same client id twice returns the first message", %{
    sender: sender,
    recipient: recipient
  } do
    client_id = Ecto.UUID.generate()

    assert {:ok, first} = send_message(sender, @conversation, %{client_id: client_id})
    assert {:ok, second} = send_message(sender, @conversation, %{client_id: client_id})
    {conversation, participants} = state()

    assert second.id == first.id
    assert conversation.seq == 1
    assert participants[recipient.id].unread_count == 1
  end

  test "a message enqueues the recipient's push and email with it", %{
    sender: sender,
    recipient: recipient
  } do
    preview = "https://static.klipy.com/ii/a/b.gif"

    {:ok, message} =
      send_message(sender, @conversation, %{
        gif: %{"width" => 200, "height" => 100, "preview" => preview}
      })

    assert [push] =
             Repo.all(from(job in Oban.Job, where: job.worker == "Flirtual.ObanWorkers.ChatPush"))

    assert push.args == %{
             "message_id" => message.id,
             "recipient_id" => recipient.id,
             "gif_preview" => preview
           }

    assert [email] =
             Repo.all(
               from(job in Oban.Job, where: job.worker == "Flirtual.ObanWorkers.ChatEmail")
             )

    assert email.args == %{"conversation_id" => @conversation, "recipient_id" => recipient.id}
  end

  test "a reply carries the message it answers", %{sender: sender, recipient: recipient} do
    assert {:ok, first} = send_message(sender, @conversation, %{text: "question"})

    assert {:ok, reply} =
             send_message(recipient, @conversation, %{text: "answer", reply_to_id: first.id})

    assert reply.reply_to.id == first.id
    assert Render.message(reply).reply_to.text == "question"
  end

  test "a system message is unread for everyone", %{sender: sender, recipient: recipient} do
    assert {:ok, message} = Chat.send_system_message(@conversation, "It's a match!")
    {conversation, participants} = state()

    assert conversation.last_message_id == message.id
    assert participants[sender.id].unread_count == 1
    assert participants[recipient.id].unread_count == 1
  end

  test "a ranged page of history still reports older messages", %{sender: sender} do
    for _ <- 1..4, do: {:ok, _} = send_message(sender)

    assert %{messages: [%{seq: 3}], more: true} = history(%{before: 4, from: 3})
    assert %{messages: [%{seq: 1}, %{seq: 2}], more: false} = history(%{before: 3, from: 1})
  end

  test "a conversation with someone no longer visible isn't counted as unread", %{
    sender: sender,
    recipient: recipient
  } do
    {:ok, _} = send_message(sender)
    unread = fn -> Chat.list_unread!(recipient.id, actor: recipient) end
    assert [%{conversation_id: @conversation}] = unread.()

    hide(sender)
    assert unread.() == []
  end

  test "a block either way leaves a conversation out of the unread ones", %{
    sender: sender,
    recipient: recipient
  } do
    {:ok, _} = send_message(sender)
    block(recipient, sender)

    assert Chat.list_unread!(recipient.id, actor: recipient) == []
  end

  test "reading up to a position leaves later messages unread", %{
    sender: sender,
    recipient: recipient
  } do
    {:ok, %{seq: seen}} = send_message(sender)
    {:ok, _} = send_message(sender)

    :ok = Chat.mark_read(@conversation, %{seq: seen}, actor: recipient)
    {_, participants} = state()
    assert %{last_read_seq: ^seen, unread_count: 1} = participants[recipient.id]

    :ok = Chat.mark_read(@conversation, actor: recipient)
    {conversation, participants} = state()
    assert participants[recipient.id].last_read_seq == conversation.seq
    assert participants[recipient.id].unread_count == 0
  end

  test "marking everything read clears every conversation", %{
    sender: sender,
    recipient: recipient
  } do
    other = insert_user("other")
    {:ok, %{id: other_conversation}} = Chat.open_conversation([sender.id, other.id], :friend)
    {:ok, _} = send_message(recipient)

    :ok = Chat.mark_all_read(actor: sender)

    assert Participant
           |> where(user_id: ^sender.id)
           |> select([participant], {participant.conversation_id, participant.unread_count})
           |> Repo.all()
           |> Enum.sort() == Enum.sort([{@conversation, 0}, {other_conversation, 0}])
  end

  test "opening an open conversation again doesn't repeat the match message", %{
    sender: sender,
    recipient: recipient
  } do
    matches = fn -> history().messages |> Enum.count(& &1.system) end
    open = fn -> Chat.open_conversation([sender.id, recipient.id], :love, %{id: @conversation}) end

    {:ok, _} = open.()
    assert matches.() == 0

    :ok = Chat.disband(@conversation)
    {:ok, _} = open.()
    {:ok, _} = open.()
    assert matches.() == 1

    assert %{messages: [message]} = history()
    assert %{kind: :match, system: true} = Render.message(message)
  end

  test "matches are told when someone stops or starts being visible", %{
    sender: sender,
    recipient: recipient
  } do
    {:ok, _} = send_message(sender)
    FlirtualWeb.Endpoint.subscribe(Broadcast.user_topic(recipient.id))

    hide(sender)
    :ok = Chat.announce_visibility(sender.id)
    assert_receive %Phoenix.Socket.Broadcast{event: "conversation", payload: %{unread: false}}

    User |> where(id: ^sender.id) |> Repo.update_all(set: [status: :visible])
    :ok = Chat.announce_visibility(sender.id)
    assert_receive %Phoenix.Socket.Broadcast{event: "conversation", payload: %{unread: true}}
  end

  test "a message is trimmed, and refused when empty, too long or badly identified", %{
    sender: sender
  } do
    send = &send_message(sender, @conversation, &1)

    assert {:ok, %{text: "hi\nthere"}} = send.(%{text: "  hi\r\nthere \n"})
    assert reason(send.(%{text: " \n "})) == :empty_message
    assert reason(send.(%{text: 5})) == :empty_message
    assert reason(send.(%{text: String.duplicate("a", 10_001)})) == :message_too_long
    assert {:ok, _} = send.(%{text: String.duplicate("😀", 10_000)})
    assert reason(send.(%{text: <<"a", 255>>})) == :invalid_message
    assert reason(send.(%{client_id: "nope"})) == :invalid_client_id
  end

  test "a GIF's size is kept only when it is plausible", %{sender: sender} do
    assert {:ok, %{gif_width: 200, gif_height: 100}} =
             send_message(sender, @conversation, %{gif: %{"width" => 200, "height" => 100}})

    assert {:ok, %{gif_width: nil, gif_height: nil}} =
             send_message(sender, @conversation, %{gif: %{"width" => 0, "height" => "tall"}})
  end

  test "an edit goes through the same checks", %{sender: sender} do
    {:ok, message} = send_message(sender)
    edit = &Chat.edit_message(@conversation, message.id, &1, actor: sender)

    assert reason(edit.("  ")) == :empty_message
    assert {:ok, %{text: "new", edited_at: %DateTime{}, version: 2}} = edit.(" new ")
    assert {:ok, %{text: "new", version: 2}} = edit.("new")
  end

  test "only its sender edits or deletes a message", %{sender: sender, recipient: recipient} do
    {:ok, message} = send_message(sender)

    assert reason(Chat.edit_message(@conversation, message.id, "mine", actor: recipient)) ==
             :message_not_found

    assert reason(Chat.delete_message(@conversation, message.id, actor: recipient)) ==
             :message_not_found
  end

  test "a deleted message leaves a tombstone and stops counting as unread", %{
    sender: sender,
    recipient: recipient
  } do
    {:ok, first} = send_message(sender)
    {:ok, second} = send_message(sender)

    assert {:ok, deleted} = Chat.delete_message(@conversation, second.id, actor: sender)
    {conversation, participants} = state()

    assert Render.message(deleted) == %{id: second.id, seq: 2, version: 3, deleted: true}
    assert conversation.last_message_id == first.id
    assert participants[recipient.id].unread_count == 1

    assert %{reset: false, messages: [%{id: id, deleted_at: %DateTime{}}]} =
             Chat.message_changes!(@conversation, 2, authorize?: false)

    assert id == second.id
  end

  test "a live message is masked for a participant and readable for an observing admin", %{
    sender: sender,
    recipient: recipient
  } do
    admin = insert_user("watcher", tags: [:moderator, :admin])

    join = fn user ->
      FlirtualWeb.ChatSocket
      |> socket(Broadcast.socket_id(user.id), %{user_id: user.id})
      |> subscribe_and_join("conversation:" <> @conversation, %{})
    end

    {:ok, %{read_only: false}, participant} = join.(recipient)
    {:ok, _} = send_message(sender, @conversation, %{text: "go to evil.com"})
    assert_push "message", %{message: %{text: "go to (Unknown link blocked)"}}
    Process.unlink(participant.channel_pid)
    assert_reply leave(participant), :ok

    assert {:error, %{reason: "not_found"}} = join.(admin)

    report(sender, recipient)
    {:ok, %{read_only: true}, observer} = join.(admin)
    {:ok, _} = send_message(sender, @conversation, %{text: "go to evil.com"})
    assert_push "message", %{message: %{text: "go to evil.com", links: []}}

    ref = push(observer, "send", %{"text" => "hi"})
    assert_reply ref, :error, %{reason: "read_only"}
  end

  test "two people exchange messages over the channel", %{sender: sender, recipient: recipient} do
    join = fn user ->
      FlirtualWeb.ChatSocket
      |> socket(Broadcast.socket_id(user.id), %{user_id: user.id})
      |> subscribe_and_join("conversation:" <> @conversation, %{})
    end

    {:ok, _, sender_socket} = join.(sender)
    {:ok, _, recipient_socket} = join.(recipient)

    ref = push(sender_socket, "send", %{"text" => "hi", "client_id" => Ecto.UUID.generate()})
    assert_reply ref, :ok, %{message: %{seq: 1, text: "hi"}}
    assert_push "message", %{message: %{seq: 1, text: "hi"}}

    ref = push(recipient_socket, "react", %{"id" => message_id(), "emoji" => "👋"})
    assert_reply ref, :ok, %{message: %{version: 2, reactions: [%{emoji: "👋"}]}}

    ref = push(recipient_socket, "read", %{"seq" => 1})
    assert_reply ref, :ok

    {_, participants} = state()
    assert participants[recipient.id].unread_count == 0
  end

  defp message_id, do: hd(history().messages).id

  test "a message to someone viewing the conversation isn't pushed to them", %{
    sender: sender,
    recipient: recipient
  } do
    FlirtualWeb.ChatSocket
    |> socket(Broadcast.socket_id(recipient.id), %{user_id: recipient.id})
    |> subscribe_and_join("conversation:" <> @conversation, %{})

    # Presence tracks after the join returns.
    assert_eventually(fn -> Broadcast.viewing?(@conversation, recipient.id) end)

    {:ok, _} = send_message(sender)

    assert Repo.all(from(job in Oban.Job, where: job.worker == "Flirtual.ObanWorkers.ChatPush")) ==
             []
  end

  defp assert_eventually(check, attempts \\ 50) do
    cond do
      check.() -> :ok
      attempts == 0 -> flunk("never became true")
      true -> Process.sleep(10) && assert_eventually(check, attempts - 1)
    end
  end

  test "leaving closes the conversation for both people", %{sender: sender, recipient: recipient} do
    {:ok, _} = send_message(sender)
    FlirtualWeb.Endpoint.subscribe(Broadcast.conversation_topic(@conversation))
    FlirtualWeb.Endpoint.subscribe(Broadcast.user_topic(sender.id))

    for {profile, target} <- [{sender, recipient}, {recipient, sender}] do
      Repo.insert!(%LikesAndPasses{
        profile_id: profile.id,
        target_id: target.id,
        type: :like,
        kind: :love
      })
    end

    assert :ok = Chat.leave_conversation(@conversation, actor: recipient)

    assert [%LikesAndPasses{profile_id: profile_id}] = Repo.all(LikesAndPasses)
    assert profile_id == sender.id

    {_, participants} = state()
    assert Enum.all?(Map.values(participants), &(&1.left_at && &1.unread_count == 0))
    assert Chat.list_unread!(recipient.id, actor: recipient) == []
    assert reason(send_message(sender)) == :not_found

    assert_receive %Phoenix.Socket.Broadcast{event: "closed"}
    assert_receive %Phoenix.Socket.Broadcast{event: "conversation", payload: %{unread: false}}
  end

  test "someone outside the conversation can't make it leave", %{sender: sender} do
    outsider = insert_user("outsider")
    FlirtualWeb.Endpoint.subscribe(Broadcast.conversation_topic(@conversation))

    assert {:error, %Ash.Error.Forbidden{}} =
             Chat.leave_conversation(@conversation, actor: outsider)

    refute_receive %Phoenix.Socket.Broadcast{event: "closed"}
    assert {:ok, _} = send_message(sender)
  end

  test "a socket token stops working once its session is gone", %{sender: sender} do
    [session, other] =
      for _ <- 1..2 do
        Repo.insert!(%Session{
          user_id: sender.id,
          hashed_token: Session.hash_token(Session.new_token()),
          expire_at: Session.new_expire_at()
        })
      end

    token = fn session ->
      {:ok, %{token: token}} = Chat.socket_token(actor: sender, context: %{session: session})
      token
    end

    first = token.(session)
    assert {:ok, _} = connect(FlirtualWeb.ChatSocket, %{"token" => first})

    Session.delete(id: session.id)

    assert :error = connect(FlirtualWeb.ChatSocket, %{"token" => first})
    assert {:ok, _} = connect(FlirtualWeb.ChatSocket, %{"token" => token.(other)})
  end

  test "an emoji ending in a newline is refused", %{sender: sender} do
    {:ok, message} = send_message(sender)

    assert {:ok, _} = Chat.react(@conversation, message.id, ":wave:", true, actor: sender)

    assert reason(Chat.react(@conversation, message.id, ":wave:\n", true, actor: sender)) ==
             :invalid_emoji
  end

  test "conversations active at the same moment aren't skipped between pages", %{
    sender: sender
  } do
    ids =
      for name <- ["a", "b", "c"] do
        other = insert_user(name)

        {:ok, conversation} =
          Chat.open_conversation([sender.id, other.id], :love, %{match_message: false})

        conversation.id
      end

    Participant
    |> where([participant], participant.user_id == ^sender.id)
    |> Repo.update_all(set: [active_at: DateTime.utc_now()])

    page = &Chat.list_conversations!(actor: sender, page: [limit: 2, offset: &1])
    first = page.(0)
    second = page.(2)

    assert first.more?
    refute second.more?

    assert Enum.sort(Enum.map(first.results ++ second.results, & &1.id)) ==
             Enum.sort([@conversation | ids])
  end

  test "the latest active conversation lists first", %{sender: sender, recipient: recipient} do
    other = insert_user("other")
    {:ok, %{id: other_id}} = Chat.open_conversation([sender.id, other.id], :love)
    {:ok, _} = send_message(recipient)

    assert [@conversation, ^other_id] =
             Enum.map(Chat.list_conversations!(actor: sender), & &1.id)
  end
end
