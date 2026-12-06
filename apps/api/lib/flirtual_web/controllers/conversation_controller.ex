defmodule FlirtualWeb.ConversationController do
  @moduledoc """
  `/v1/conversations`: the four routes the watch calls (`list`, `list_messages`,
  `send_message`, `mark_conversation_read`), in the shape it decodes until it moves onto the
  generated client; from TalkJS while it is configured, else from `Flirtual.Chat`. The app
  reads TalkJS's through `Flirtual.Chat.TalkjsConversation` instead.
  """
  use FlirtualWeb, :controller

  import Plug.Conn
  import Flirtual.Utilities, only: [exclude_nil: 1]
  import FlirtualWeb.Utilities
  import Phoenix.Controller

  alias Flirtual.{Chat, Conversation, LegacyShortUUID, Policy, Talkjs}
  alias Flirtual.Chat.{Links, Render}

  action_fallback(FlirtualWeb.FallbackController)

  def list(conn, params) do
    user = conn.assigns[:session].user

    if Chat.enabled?() do
      watch_list(conn, user, params["cursor"])
    else
      with {:ok, {data, metadata}} <- Conversation.list(user.id, params["cursor"]),
           data <- Policy.filter(data, conn, :read),
           data <- Policy.transform(conn, data) do
        json_with_etag(conn, %{data: data, metadata: metadata})
      else
        {:error, :upstream} -> {:error, {:bad_gateway, :upstream}}
        {:error, :invalid_limit} -> {:error, {:bad_request, :invalid_limit}}
      end
    end
  end

  def list_messages(conn, %{"conversation_id" => conversation_id} = params) do
    before = if is_binary(params["before"]), do: params["before"]

    if Chat.enabled?() do
      watch_messages(conn, conversation_id, before)
    else
      with {:ok, conversation} <- Conversation.get(conversation_id),
           :ok <- Policy.can(conn, :read, conversation),
           {:ok, messages} <- Conversation.list_messages(conversation_id, before) do
        json(conn, Policy.transform(conn, messages))
      else
        error -> conversation_error(error)
      end
    end
  end

  def send_message(conn, %{"conversation_id" => conversation_id, "text" => text}) do
    user = conn.assigns[:session].user

    if Chat.enabled?() do
      case Chat.send_message(conversation_id, %{text: text}, actor: user) do
        {:ok, message} -> json(conn, Render.message(message))
        {:error, error} -> chat_error(error)
      end
    else
      with {:ok, conversation} <- Conversation.get(conversation_id),
           :ok <- Policy.can(conn, :send_message, conversation),
           {:ok, result} <-
             Talkjs.create_messages(conversation_id, [
               %{
                 "text" => text,
                 "sender" => LegacyShortUUID.decode!(user.id),
                 "type" => "UserMessage"
               }
             ]) do
        json(conn, result)
      else
        error -> conversation_error(error)
      end
    end
  end

  def send_message(_conn, _params), do: {:error, {:bad_request, :missing_text}}

  def mark_conversation_read(conn, %{"conversation_id" => conversation_id}) do
    user = conn.assigns[:session].user

    if Chat.enabled?() do
      case Chat.mark_conversation_read(conversation_id, actor: user) do
        :ok -> json(conn, %{success: true})
        {:error, error} -> chat_error(error)
      end
    else
      with {:ok, conversation} <- Conversation.get(conversation_id),
           :ok <- Policy.can(conn, :read, conversation),
           {:ok, _} <- Talkjs.mark_conversation_read(conversation_id, user.id) do
        json(conn, %{success: true})
      else
        error -> conversation_error(error)
      end
    end
  end

  defp conversation_error({:error, :not_found}),
    do: {:error, {:not_found, :conversation_not_found}}

  defp conversation_error({:error, {:unauthorized, _}}),
    do: {:error, {:not_found, :conversation_not_found}}

  defp conversation_error({:error, :upstream}), do: {:error, {:bad_gateway, :upstream}}
  defp conversation_error(error), do: error

  defp chat_error(error) do
    case Chat.Error.reason(error) do
      :not_found -> {:error, {:not_found, :conversation_not_found}}
      :rate_limited -> {:error, {:too_many_requests, :rate_limited}}
      reason -> {:error, {:bad_request, reason}}
    end
  end

  # Kept for the watch: `GET /v1/conversations`, as it decodes `ConversationList`.
  @watch_page_size 10

  defp watch_list(conn, user, cursor) do
    offset =
      case Integer.parse(cursor || "") do
        {offset, ""} when offset >= 0 -> offset
        _ -> 0
      end

    page =
      Chat.list_conversations!(
        actor: user,
        page: [limit: @watch_page_size, offset: offset],
        load: [:user_id, :unread, :participants, :last_message]
      )

    json(conn, %{
      data: Enum.map(page.results, &watch_conversation(&1, user.id)),
      metadata:
        exclude_nil(%{next: if(page.more?, do: Integer.to_string(offset + @watch_page_size))})
    })
  end

  defp watch_conversation(conversation, viewer_id) do
    exclude_nil(%{
      id: conversation.id,
      kind: conversation.kind,
      user_id: conversation.user_id,
      is_unread: conversation.unread,
      created_at: conversation.created_at,
      last_message:
        case conversation.last_message do
          %{deleted_at: nil} = message ->
            watch_message(message, conversation.participants, viewer_id)

          _ ->
            nil
        end
    })
  end

  # Kept for the watch: `GET /v1/conversations/:id/messages`, as it decodes `[Message]`: the
  # latest page, or the one before the message `before` names, newest first.
  defp watch_messages(conn, conversation_id, before) do
    user = conn.assigns[:session].user

    with {:ok, conversation} <-
           Chat.get_conversation(conversation_id, actor: user, load: [:participants]),
         {:ok, before} <- watch_before(conversation_id, before, user),
         {:ok, %{messages: messages}} <-
           Chat.list_messages(conversation_id, %{before: before}, actor: user) do
      json(
        conn,
        messages
        |> Enum.reverse()
        |> Enum.map(&watch_message(&1, conversation.participants, user.id))
      )
    else
      _ -> {:error, {:not_found, :conversation_not_found}}
    end
  end

  defp watch_before(_conversation_id, nil, _user), do: {:ok, nil}

  defp watch_before(conversation_id, message_id, user) do
    with {:ok, message_id} <- LegacyShortUUID.cast(message_id),
         {:ok, %{conversation_id: ^conversation_id, seq: seq}} <-
           Chat.get_message(message_id, actor: user) do
      {:ok, seq}
    else
      _ -> :error
    end
  end

  defp watch_message(message, participants, viewer_id) do
    exclude_nil(%{
      id: message.id,
      content: Links.mask(message.text),
      sender_id: message.sender_id,
      viewed:
        message.sender_id == viewer_id or
          Enum.any?(participants, &(&1.user_id == viewer_id and &1.last_read_seq >= message.seq)),
      system: message.system,
      kind: message.kind,
      created_at: message.created_at
    })
  end
end
