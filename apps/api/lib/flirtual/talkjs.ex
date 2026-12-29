defmodule Flirtual.Talkjs do
  use Flirtual.Logger, :talkjs

  require Flirtual.Utilities
  import Flirtual.Utilities

  alias Flirtual.Accounts.User
  alias Flirtual.LegacyShortUUID
  alias Flirtual.ObanWorkers

  require Ash.Query

  defp config(key) do
    Application.get_env(:flirtual, Flirtual.Talkjs)[key]
  end

  def configured? do
    config(:access_token) not in [nil, ""] and config(:app_id) not in [nil, ""]
  end

  @doc "Brings each user's TalkJS user in line with their account: `:ok`, or the first error."
  def sync_users(user_ids) do
    User
    |> Ash.Query.filter(id in ^user_ids)
    |> Ash.read!(authorize?: false)
    |> Enum.map(&update_user/1)
    |> Enum.find(:ok, &match?({:error, _}, &1))
  end

  def new_url(pathname, query) do
    URI.parse("https://api.talkjs.com/v1/" <> config(:app_id) <> "/" <> pathname)
    |> then(&if(is_nil(query), do: &1, else: Map.put(&1, :query, URI.encode_query(query))))
    |> URI.to_string()
  end

  def new_conversation_id(%{id: user_id}, %{id: target_user_id}),
    do: new_conversation_id(user_id, target_user_id)

  def new_conversation_id(user_id, target_user_id)
      when is_binary(user_id) and is_binary(target_user_id) do
    Enum.sort([
      user_id,
      target_user_id
    ])
    |> Jason.encode!()
    |> then(&:crypto.hash(:sha, &1))
    |> Base.encode16(case: :lower)
    |> String.slice(0, 20)
  end

  def new_user_signature(user_id) do
    case config(:access_token) do
      access_token when access_token in [nil, ""] ->
        nil

      access_token ->
        :crypto.mac(:hmac, :sha256, access_token, LegacyShortUUID.decode!(user_id))
        |> Base.encode16(case: :lower)
    end
  end

  @doc """
  Mints a short-lived TalkJS user token (JWT, HS256) signed with the secret key.

  Used for token-based authentication, replacing the non-expiring HMAC signature.
  See https://talkjs.com/docs/Features/Security/Advanced_Authentication/.
  """
  def new_user_token(user_id, expires_in \\ 3600) when is_binary(user_id) do
    case {config(:access_token), config(:app_id)} do
      {access_token, app_id} when access_token in [nil, ""] or app_id in [nil, ""] ->
        nil

      {access_token, app_id} ->
        signer = Joken.Signer.create("HS256", access_token)

        expires_at =
          DateTime.utc_now()
          |> DateTime.add(expires_in, :second)
          |> DateTime.to_unix()

        case Joken.generate_and_sign(
               %{},
               %{
                 "tokenType" => "user",
                 "iss" => app_id,
                 "sub" => LegacyShortUUID.decode!(user_id),
                 "exp" => expires_at
               },
               signer
             ) do
          {:ok, token, _claims} -> token
          _ -> nil
        end
    end
  end

  def fetch(method, pathname, body \\ nil, options \\ []) do
    raw_body = if(is_nil(body), do: "", else: Jason.encode!(body))

    case {config(:access_token), config(:app_id)} do
      {access_token, app_id} when access_token in [nil, ""] or app_id in [nil, ""] ->
        log(
          :warning,
          [method, pathname],
          "Requested dropped because Talk.js was not properly configured. If this is unintentional, set both the TALKJS_APP_ID and TALKJS_ACCESS_TOKEN environment variables."
        )

        {:error, :not_configured}

      {access_token, _} ->
        url = new_url(pathname, Keyword.get(options, :query))
        log(:debug, [method, url], body)

        [
          method: method,
          url: url,
          body: raw_body,
          headers: [
            {"authorization", "Bearer " <> access_token},
            {"content-type", "application/json"}
          ],
          decode_body: false,
          retry: &retry_closed/2,
          max_retries: 1,
          retry_delay: 0,
          finch: [name: Flirtual.Finch]
        ]
        |> Keyword.merge(config(:req_options) || [])
        |> Req.request()
    end
  end

  defp retry_closed(%Req.Request{method: method}, %Req.TransportError{reason: :closed}),
    do: method in [:get, :head]

  defp retry_closed(_, _), do: false

  def batch(operations) when length(operations) > 10 do
    case Enum.all?(
           operations
           |> Enum.chunk_every(10)
           |> Enum.map(fn chunk ->
             %{"operations" => chunk}
             |> ObanWorkers.TalkjsBatch.new()
             |> Oban.insert()
           end),
           &match?({:ok, _}, &1)
         ) do
      true -> {:ok, length(operations)}
      false -> :error
    end
  end

  def batch(operations) do
    case fetch(:post, "batch", operations) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, Jason.decode!(body)}
    end
  end

  def get_user(user_id) do
    case fetch(:get, "users/" <> LegacyShortUUID.decode!(user_id)) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, Jason.decode!(body)}

      {:ok, %Req.Response{status: 404}} ->
        {:error, :not_found}

      {:error, :not_configured} ->
        {:ok, nil}

      _ ->
        {:error, :unknown}
    end
  end

  def update_user(%User{} = user) do
    user =
      Ash.load!(
        user,
        [
          :display_name,
          :locale,
          avatar_url: %{variant: "icon"},
          preferences: :email_notifications
        ],
        authorize?: false
      )

    # A deleted account is only kept while it's retained; it hears from no one.
    deleted? = not is_nil(user.deleted_at)

    update_user(
      user.id,
      %{
        name: user.display_name,
        email:
          if(user.email && not deleted? && user.preferences.email_notifications.messages,
            do: [user.email],
            else: []
          ),
        photoUrl: user.avatar_url,
        locale: user.locale,
        role: "user"
      }
      |> Map.merge(if(deleted?, do: %{pushTokens: nil}, else: %{}))
    )
  end

  def remove_push_token(%{id: _} = user, type, token) do
    push_key = "#{type}:#{token}"

    update_user(user.id, %{
      pushTokens: %{
        push_key => nil
      }
    })
  end

  def remove_push_tokens(%{id: _} = user) do
    update_user(user.id, %{
      pushTokens: nil
    })
  end

  def update_push_tokens(%User{} = user) do
    case get_user(user.id) do
      {:ok, nil} ->
        {:ok, nil}

      {:ok, %{"id" => _} = talkjs_user} ->
        put_push_tokens(user, talkjs_user["pushTokens"] || %{})

      {:ok, %{}} ->
        create_with_push_tokens(user)

      {:error, :not_found} ->
        create_with_push_tokens(user)

      error ->
        error
    end
  end

  defp create_with_push_tokens(%User{} = user) do
    with {:ok, _} <- update_user(user), do: put_push_tokens(user, %{})
  end

  defp put_push_tokens(%User{} = user, push_tokens) do
    local_tokens =
      (for(token <- user.apns_tokens, do: {"apns:#{token}", true}) ++
         for(token <- user.fcm_tokens, do: {"fcm:#{token}", true}))
      |> Map.new()

    talkjs_tokens =
      push_tokens
      |> Enum.filter(fn {_token, registered} -> registered == true end)
      |> Map.new()

    additions = Map.drop(local_tokens, Map.keys(talkjs_tokens))

    removals =
      Map.drop(talkjs_tokens, Map.keys(local_tokens))
      |> Enum.map(fn {token, _registered} -> {token, nil} end)
      |> Map.new()

    diff = Map.merge(additions, removals)

    if map_size(diff) > 0 do
      update_user(user.id, %{
        pushTokens: diff
      })
    else
      {:ok, nil}
    end
  end

  # What a deleted user is called in conversations they were in: stable, and not their name.
  defp deleted_name(user_id),
    do:
      "Deleted " <>
        (:crypto.hash(:sha, user_id) |> Base.encode16(case: :lower) |> String.slice(0..8))

  @doc "Anonymises a deleted user's TalkJS user and deletes their conversations."
  def delete_user(user_id) when is_uid(user_id) do
    with {:ok, talkjs_user} <-
           update_user(user_id, %{
             name: deleted_name(user_id),
             email: nil,
             photoUrl: nil,
             role: nil,
             pushTokens: nil
           }),
         {:ok, _} <- delete_user_conversations(user_id) do
      {:ok, talkjs_user}
    else
      reason ->
        log(:error, [:delete_user, user_id], reason)
        reason
    end
  end

  def delete_user_conversations(user_id, options \\ []) when is_uid(user_id) do
    soft = Keyword.get(options, :soft, false)

    list_conversations(user_id)
    |> Enum.map(
      &if soft do
        &1.participants
        |> Map.keys()
        |> Enum.map(fn participant_id ->
          delete_participant(&1["id"], participant_id)
        end)
      else
        delete_conversation(&1["id"])
      end
    )
    |> then(
      &Enum.reduce(&1, {:ok, length(&1)}, fn item, _ ->
        case item do
          {:error, _} -> item
          {:ok, _} -> {:ok, length(&1)}
        end
      end)
    )
  end

  def update_user(user_id, params) do
    case fetch(:put, "users/" <> LegacyShortUUID.decode!(user_id), params) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, Jason.decode!(body)}

      {:error, :not_configured} ->
        {:ok, nil}

      _ ->
        {:error, :unknown}
    end
  end

  def update_conversation(conversation_id, data) do
    case fetch(:put, "conversations/" <> conversation_id, data) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, Jason.decode!(body)}

      {:error, :not_configured} ->
        {:ok, nil}
    end
  end

  def add_participant(conversation_id, user_id, observer \\ false) do
    case fetch(
           :put,
           "conversations/" <>
             conversation_id <> "/participants/" <> LegacyShortUUID.decode!(user_id),
           if observer do
             %{
               "access" => "Read",
               "notify" => false
             }
           else
             %{}
           end
         ) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, Jason.decode!(body)}

      # Two people who never matched have no conversation to join.
      {:ok, %Req.Response{status: 404}} ->
        {:error, :not_found}

      {:error, :not_configured} ->
        {:ok, nil}
    end
  end

  def delete_participants(user_id: user_id, target_id: target_id)
      when is_uid(user_id) and is_uid(target_id) do
    conversation_id = new_conversation_id(user_id, target_id)

    with {:ok, _} <- delete_participant(conversation_id, user_id),
         {:ok, _} <- delete_participant(conversation_id, target_id) do
      {:ok, nil}
    end
  end

  def delete_participant(conversation_id, user_id) do
    case fetch(
           :delete,
           "conversations/" <>
             conversation_id <> "/participants/" <> LegacyShortUUID.decode!(user_id)
         ) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, Jason.decode!(body)}

      {:ok, %Req.Response{status: 404, body: body}} ->
        {:ok, Jason.decode!(body)}

      {:error, :not_configured} ->
        {:ok, nil}
    end
  end

  def delete_conversation(conversation_id) do
    case fetch(:delete, "conversations/" <> conversation_id) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, Jason.decode!(body)}

      {:ok, %Req.Response{status: 404, body: body}} ->
        {:ok, Jason.decode!(body)}

      {:error, :not_configured} ->
        {:ok, nil}
    end
  end

  def create_messages(conversation_id, messages) do
    case fetch(:post, "conversations/" <> conversation_id <> "/messages", messages) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, Jason.decode!(body)}

      {:error, :not_configured} ->
        {:ok, nil}

      _ ->
        {:error, :unknown}
    end
  end

  def list_conversations(user_id, options \\ []) do
    case fetch(:get, "users/" <> LegacyShortUUID.decode!(user_id) <> "/conversations", nil,
           query: options
         ) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        Jason.decode!(body)["data"]

      {:error, :not_configured} ->
        []
    end
  end

  def mark_conversations_read(user_id) when is_uid(user_id) do
    participant_id = LegacyShortUUID.decode!(user_id)

    list_conversations(user_id, %{"limit" => 100, "unreadsOnly" => true})
    |> Enum.with_index()
    |> Enum.map(fn {conversation, index} ->
      [index, "POST", "/conversations/" <> conversation["id"] <> "/readBy/" <> participant_id]
    end)
    |> batch()
  end

  def mark_conversation_read(conversation_id, user_id) when is_uid(user_id) do
    case fetch(
           :post,
           "conversations/" <>
             conversation_id <> "/readBy/" <> LegacyShortUUID.decode!(user_id)
         ) do
      {:ok, %Req.Response{status: 200}} ->
        {:ok, nil}

      {:error, :not_configured} ->
        {:ok, nil}

      _ ->
        {:error, :unknown}
    end
  end
end
