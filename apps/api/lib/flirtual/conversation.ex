defmodule Flirtual.Conversation do
  use Flirtual.Schema, primary_key: :id
  use Flirtual.Logger, :conversation

  require Flirtual.Utilities
  import Flirtual.Utilities

  alias Flirtual.Chat
  alias Flirtual.Conversation
  alias Flirtual.Conversation.Message
  alias Flirtual.Conversation.Cursor
  alias Flirtual.LegacyShortUUID
  alias Flirtual.Talkjs
  alias Flirtual.User.Profile.LikesAndPasses

  embedded_schema do
    field :subject, :string
    field :kind, Ecto.Enum, values: Ecto.Enum.values(LikesAndPasses, :kind)

    field :participants, {:array, :binary_id}
    field :last_message, :map
    field :is_unread, :boolean, virtual: false

    field :user_id, :binary_id, virtual: true

    timestamps(updated_at: false)
  end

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

    def map(self, data) do
      %{
        previous: self |> previous(data) |> encode(),
        next: self |> next(data) |> encode(),
        page: self.page
      }
      |> exclude_nil()
    end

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

    def next(_, []), do: nil

    def next(%Cursor{} = self, data) do
      if length(data) == self.limit do
        last_conversation = data |> List.last()

        %Cursor{
          before:
            (last_conversation[:last_message] || last_conversation)[:created_at]
            |> DateTime.to_unix(:millisecond),
          last_before: self.before,
          page: self.page + 1,
          limit: self.limit
        }
      else
        nil
      end
    end

    def previous(%Cursor{page: 1}, _), do: nil

    def previous(%Cursor{} = self, _) do
      %Cursor{
        before: self.last_before,
        last_before: nil,
        page: self.page - 1,
        limit: self.limit
      }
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

  def list(user_id, token \\ nil) do
    cursor = Cursor.decode(token)

    query =
      %{
        limit: cursor.limit,
        lastMessageBefore: if(is_integer(cursor.before), do: cursor.before)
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
      data = data |> decode() |> Enum.reject(&is_nil/1)

      {:ok, {data, Cursor.map(cursor, data)}}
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
    use Flirtual.Schema, primary_key: :id

    embedded_schema do
      field :content, :string
      field :sender_id, :binary_id

      field :seen_by, {:array, :binary_id}
      field :system, :boolean
      field :kind, Ecto.Enum, values: [:match]

      field :viewed, :boolean, virtual: true

      timestamps(updated_at: false)
    end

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
