defmodule Flirtual.Conversation do
  @moduledoc "A TalkJS conversation, as TalkJS's REST API answers with it."
  use Flirtual.Logger, :conversation

  require Flirtual.Utilities
  import Flirtual.Utilities

  alias Flirtual.Chat
  alias Flirtual.Conversation
  alias Flirtual.Conversation.Message
  alias Flirtual.Conversation.Cursor
  alias Flirtual.LegacyShortUUID
  alias Flirtual.Talkjs

  defstruct [:id, :kind, :participants, :last_message, :is_unread, :created_at]

  def encode(:kind, :love), do: "❤️"
  def encode(:kind, :friend), do: "✌️"

  defp decode(:subject, subject) do
    if String.contains?(subject, "✌️") do
      :friend
    else
      :love
    end
  end

  defp decode([]), do: []
  defp decode(data) when is_list(data), do: Enum.map(data, &decode(&1))

  defp decode(%{"participants" => participants}) when participants === %{}, do: nil

  defp decode(%{} = data) do
    %Conversation{
      id: data["id"],
      kind: decode(:subject, data["subject"]),
      participants:
        data["participants"]
        # Filter out read-only admin observers
        |> Enum.filter(fn {_, info} -> info["access"] != "Read" end)
        |> Enum.map(fn {id, _} -> LegacyShortUUID.encode!(id) end),
      last_message: data["lastMessage"] |> Message.decode(),
      is_unread: data["isUnread"],
      created_at: DateTime.from_unix!(data["createdAt"], :millisecond)
    }
  end

  defmodule Cursor do
    import Flirtual.Utilities

    @derive [{Jason.Encoder, only: [:page, :limit]}]
    defstruct before: nil, last_before: nil, page: 0, limit: 10

    @max_limit 100

    defguardp is_position(value)
              when is_nil(value) or is_integer(value) or
                     (is_tuple(value) and tuple_size(value) == 2 and is_integer(elem(value, 0)) and
                        is_binary(elem(value, 1)))

    def first(), do: %Cursor{}

    def encode(nil), do: nil

    def encode(%Cursor{page: page} = cursor)
        when is_integer(page) and page > 0 do
      :erlang.term_to_binary(
        {
          cursor.last_before,
          cursor.before,
          cursor.page,
          cursor.limit
        },
        [
          :compressed
        ]
      )
      |> Base.url_encode64()
    end

    def encode(_), do: nil

    # sobelow_skip ["Misc.BinToTerm"]
    def decode(token) when is_binary(token) do
      with {:ok, binary} <- Base.url_decode64(token),
           {
             last_before,
             before,
             page,
             limit
           }
           when is_position(last_before) and is_position(before) and is_integer(page) and
                  is_integer(limit) <-
             :erlang.binary_to_term(binary, [:safe]) do
        %Cursor{
          before: before,
          last_before: last_before,
          page: page,
          limit: limit |> max(1) |> min(@max_limit)
        }
      else
        _ -> first()
      end
    end

    def decode(_), do: first()

    @doc "The cursor of the page starting before a time, or none without one."
    def next(_, nil), do: nil

    def next(%Cursor{} = self, before) do
      %Cursor{before: before, last_before: self.before, page: self.page + 1, limit: self.limit}
    end
  end

  def get(conversation_id) when is_binary(conversation_id) do
    with {:ok, %Req.Response{body: body}} <-
           Talkjs.fetch(
             :get,
             "conversations/" <> conversation_id,
             nil
           ),
         {:ok, data} <- Jason.decode(body),
         %{"id" => _} <- data,
         %Conversation{} = conversation <- decode(data) do
      {:ok, conversation}
    else
      nil ->
        {:error, :not_found}

      %{"errorCode" => "CONVERSATION_NOT_FOUND"} ->
        {:error, :not_found}

      reason ->
        log(:error, [:get], reason: reason)
        {:error, :upstream}
    end
  end

  # TalkJS can't filter by what a conversation's last message is, so a filtered page reads
  # through full ones until it's filled, or this many requests have been made.
  @filtered_requests 5
  @filtered_first_limit 30
  @filtered_limit 100

  @doc """
  A page of someone's conversations, the latest active first, and the token of the next one.
  `started` keeps only those someone has written in since the match, or only those no one has;
  a page can then come back short, or empty, with a next one.
  """
  def list(user_id, token \\ nil, started \\ nil) do
    cursor = Cursor.decode(token)
    limit = if is_nil(started), do: cursor.limit, else: @filtered_first_limit

    with {:ok, {conversations, before}} <-
           collect(user_id, cursor.before, cursor.limit, started, limit, @filtered_requests) do
      {:ok, {conversations, cursor |> Cursor.next(before) |> Cursor.encode()}}
    end
  end

  defp collect(user_id, before, wanted, started, limit, requests) do
    with {:ok, data} <- fetch_page(user_id, before, limit) do
      matching =
        for item <- data,
            conversation = decode(item),
            is_nil(started) or started?(conversation) == started,
            do: {conversation, position(item)}

      {taken, left} = Enum.split(matching, wanted)
      conversations = Enum.map(taken, &elem(&1, 0))
      missing = wanted - length(taken)

      cond do
        left != [] ->
          {:ok, {conversations, taken |> List.last() |> elem(1)}}

        length(data) < limit ->
          {:ok, {conversations, nil}}

        missing == 0 or requests == 1 or is_nil(started) ->
          {:ok, {conversations, data |> List.last() |> position()}}

        true ->
          before = data |> List.last() |> position()

          with {:ok, {more, before}} <-
                 collect(user_id, before, missing, started, @filtered_limit, requests - 1),
               do: {:ok, {conversations ++ more, before}}
      end
    end
  end

  defp started?(%Conversation{last_message: nil}), do: false
  defp started?(%Conversation{last_message: %Message{kind: kind}}), do: kind != :match

  defp position(%{"lastMessage" => %{"createdAt" => created_at}}), do: created_at
  defp position(%{"createdAt" => created_at}), do: created_at

  defp fetch_page(user_id, before, limit) do
    query =
      %{
        limit: limit,
        lastMessageBefore: if(is_integer(before), do: before)
      }
      |> exclude_nil()

    with {:ok, %Req.Response{body: body}} <-
           Talkjs.fetch(
             :get,
             "users/" <> LegacyShortUUID.decode!(user_id) <> "/conversations",
             nil,
             query: query
           ),
         {:ok, body} <- Jason.decode(body),
         %{"data" => data} when is_list(data) <- body do
      {:ok, data}
    else
      %{"errorCode" => "LIMIT_OUT_OF_BOUNDS"} ->
        {:error, :invalid_limit}

      reason ->
        log(:error, [:list], reason: reason)
        {:error, :upstream}
    end
  end

  def list_messages(conversation_id, before \\ nil) do
    query =
      %{
        limit: 30,
        startingAfter: before
      }
      |> exclude_nil()

    with {:ok, %Req.Response{status: 200, body: body}} <-
           Talkjs.fetch(
             :get,
             "conversations/" <> conversation_id <> "/messages",
             nil,
             query: query
           ),
         {:ok, %{"data" => data}} when is_list(data) <- Jason.decode(body) do
      {:ok, Message.decode(data)}
    else
      {:error, :not_configured} ->
        {:ok, []}

      reason ->
        log(:error, [:list_messages], reason: reason)
        {:error, :upstream}
    end
  end

  defmodule Message do
    @moduledoc "A message in a TalkJS conversation; `kind` is `:match` for the match notice."
    defstruct [:id, :content, :sender_id, :seen_by, :system, :kind, :created_at]

    def decode([]), do: []
    def decode(data) when is_list(data), do: Enum.map(data, &decode(&1))

    def decode(%{} = data) do
      %Message{
        id: data["id"],
        content: data["text"],
        sender_id:
          case data["senderId"] do
            sender_id when is_uuid(sender_id) ->
              LegacyShortUUID.encode!(sender_id)

            _ ->
              nil
          end,
        seen_by: data["readBy"] |> Enum.map(&LegacyShortUUID.encode!/1),
        system: data["type"] === "SystemMessage",
        kind:
          if(data["type"] === "SystemMessage" and data["text"] === Chat.match_message(),
            do: :match
          ),
        created_at: DateTime.from_unix!(data["createdAt"], :millisecond)
      }
    end

    def decode(_), do: nil
  end
end
