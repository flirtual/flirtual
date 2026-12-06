defmodule FlirtualWeb.ConversationChannel do
  use Phoenix.Channel

  alias Flirtual.{Chat, Users}
  alias Flirtual.Chat.{Broadcast, Render}
  alias FlirtualWeb.Presence

  intercept(["closed", "message"])

  @impl true
  def join("conversation:" <> conversation_id, params, socket) do
    actor = Users.get(socket.assigns.user_id, [])

    case actor &&
           Chat.get_conversation(conversation_id,
             actor: actor,
             load: [:role, :participants]
           ) do
      {:ok, conversation} ->
        role = conversation.role
        active = Enum.filter(conversation.participants, &is_nil(&1.left_at))
        participant = Enum.find(active, &(&1.user_id == actor.id))

        socket =
          socket
          |> assign(:conversation_id, conversation_id)
          |> assign(:role, role)

        if role == :participant, do: send(self(), :track)
        send(self(), {:joined, conversation.seq})

        {:ok,
         Map.merge(snapshot(socket, actor, params["after"]), %{
           seq: conversation.seq,
           read_only: role != :participant,
           last_read_seq: participant && participant.last_read_seq,
           participant_ids: Enum.map(active, & &1.user_id)
         }), socket}

      _ ->
        {:error, %{reason: "not_found"}}
    end
  end

  defp render(socket, message),
    do: Render.message(message, unmasked: socket.assigns.role == :observer)

  defp snapshot(socket, actor, after_version) when is_integer(after_version) do
    case Chat.list_message_changes!(socket.assigns.conversation_id, after_version, actor: actor) do
      %{reset: false, messages: messages} -> %{changes: Enum.map(messages, &render(socket, &1))}
      %{reset: true} -> snapshot(socket, actor, nil)
    end
  end

  defp snapshot(socket, actor, _) do
    %{messages: messages, more: more} =
      Chat.list_messages!(socket.assigns.conversation_id, actor: actor)

    %{messages: Enum.map(messages, &render(socket, &1)), more: more}
  end

  @impl true
  def handle_info(:track, socket) do
    {:ok, _} =
      Presence.track(
        self(),
        Broadcast.viewing_topic(socket.assigns.conversation_id),
        socket.assigns.user_id,
        %{}
      )

    {:noreply, socket}
  end

  def handle_info({:joined, seq}, socket) do
    case Chat.list_message_changes(socket.assigns.conversation_id, seq, actor: actor(socket)) do
      {:ok, %{reset: false, messages: messages}} ->
        Enum.each(messages, &push(socket, "message", %{message: render(socket, &1)}))

      _ ->
        :ok
    end

    {:noreply, socket}
  end

  @impl true
  def handle_out("message", %{message: message}, socket) do
    push(socket, "message", %{message: render(socket, message)})
    {:noreply, socket}
  end

  def handle_out("closed", _payload, socket) do
    push(socket, "closed", %{})
    {:stop, :normal, socket}
  end

  @impl true
  def handle_in(event, params, socket) do
    handle(event, params, socket)
  rescue
    DBConnection.ConnectionError -> {:reply, {:error, %{reason: "busy"}}, socket}
  end

  defp handle("history", %{"before" => before} = params, socket) when is_integer(before) do
    from = if is_integer(params["from"]), do: params["from"]

    reply(
      socket,
      Chat.list_messages(
        socket.assigns.conversation_id,
        %{before: before, from: from, limit: if(from, do: 100, else: 30)},
        actor: actor(socket)
      ),
      fn %{messages: messages, more: more} ->
        %{messages: Enum.map(messages, &render(socket, &1)), more: more}
      end
    )
  end

  defp handle("changes", %{"after" => after_version}, socket) when is_integer(after_version) do
    {:reply, {:ok, snapshot(socket, actor(socket), after_version)}, socket}
  end

  defp handle(_, _, %{assigns: %{role: :observer}} = socket),
    do: {:reply, {:error, %{reason: "read_only"}}, socket}

  defp handle("read", params, socket) do
    seq = if is_integer(params["seq"]), do: params["seq"]

    _ =
      Chat.mark_conversation_read(socket.assigns.conversation_id, %{seq: seq},
        actor: actor(socket)
      )

    {:reply, :ok, socket}
  end

  defp handle("send", params, socket) do
    write(
      socket,
      Chat.send_message(
        socket.assigns.conversation_id,
        %{
          text: params["text"],
          client_id: params["client_id"],
          reply_to_id: params["reply_to_id"],
          gif: params["gif"]
        },
        actor: actor(socket)
      )
    )
  end

  defp handle("edit", %{"id" => message_id, "text" => text}, socket) do
    write(
      socket,
      Chat.edit_message(socket.assigns.conversation_id, message_id, text, actor: actor(socket))
    )
  end

  defp handle("delete", %{"id" => message_id}, socket) do
    write(
      socket,
      Chat.delete_message(socket.assigns.conversation_id, message_id, actor: actor(socket))
    )
  end

  defp handle("react", %{"id" => message_id, "emoji" => emoji} = params, socket) do
    write(
      socket,
      Chat.react_to_message(
        socket.assigns.conversation_id,
        message_id,
        emoji,
        params["add"] != false,
        actor: actor(socket)
      )
    )
  end

  defp handle(_, _, socket), do: {:reply, {:error, %{reason: "bad_request"}}, socket}

  defp write(socket, result),
    do: reply(socket, result, &%{message: Render.message(&1)})

  defp reply(socket, {:ok, result}, render), do: {:reply, {:ok, render.(result)}, socket}

  defp reply(socket, {:error, error}, _render),
    do: {:reply, {:error, %{reason: Atom.to_string(Chat.Error.reason(error))}}, socket}

  defp actor(socket), do: Users.get(socket.assigns.user_id, [])
end
