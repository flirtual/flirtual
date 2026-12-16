defmodule Flirtual.Listmonk do
  use Flirtual.Logger, :listmonk

  alias Flirtual.Accounts
  alias Flirtual.Accounts.User

  require Ash.Query

  defp config(key) do
    Application.get_env(:flirtual, Flirtual.Listmonk)[key]
  end

  def configured?, do: Enum.all?([:url, :username, :password], &(config(&1) not in [nil, ""]))

  @doc "Brings each user's Listmonk subscriber in line with their account: `:ok`, or the first error."
  def sync_users(user_ids) do
    User
    |> Ash.Query.filter(id in ^user_ids)
    |> Ash.read!(load: [:profile, preferences: :email_notifications], authorize?: false)
    |> Enum.map(&update_subscriber/1)
    |> Enum.find(:ok, &match?({:error, _}, &1))
  end

  def new_url(pathname, query) do
    URI.parse(config(:url) <> "/api/" <> pathname)
    |> then(&if(is_nil(query), do: &1, else: Map.put(&1, :query, URI.encode_query(query))))
    |> URI.to_string()
  end

  def fetch(method, pathname, body \\ nil, options \\ []) do
    case {config(:url), config(:username), config(:password)} do
      {basename, username, password}
      when basename in [nil, ""] or username in [nil, ""] or password in [nil, ""] ->
        log(
          :warning,
          [method, pathname],
          "Requested dropped because Listmonk was not properly configured. If this is unintentional, ensure the following environment variables are set: LISTMONK_URL, LISTMONK_USERNAME and LISTMONK_PASSWORD."
        )

        {:error, :not_configured}

      {basename, username, password} ->
        raw_body = if(is_nil(body), do: "", else: Jason.encode!(body))
        query = Keyword.get(options, :query)

        url =
          URI.parse(basename <> "/api/" <> pathname)
          |> then(
            &if(is_nil(query),
              do: &1,
              else: Map.put(&1, :query, URI.encode_query(query))
            )
          )
          |> URI.to_string()

        log(:debug, [method, url], body)

        Req.request(
          method: method,
          url: url,
          body: raw_body,
          headers: [
            {"content-type", "application/json"}
          ],
          auth: {:basic, username <> ":" <> password},
          decode_body: false,
          retry: false,
          finch: [name: finch(basename)]
        )
    end
  end

  defp finch(basename) do
    if String.ends_with?(URI.parse(basename).host, [".flycast", ".internal"]),
      do: Flirtual.FinchInternal,
      else: Flirtual.Finch
  end

  def get_subscriber_lists(%User{} = user) do
    if user.preferences.email_notifications.newsletter and is_nil(user.banned_at) and
         is_nil(user.deactivated_at) do
      [config(:newsletter_list_id), config(:everyone_list_id)]
    else
      [config(:everyone_list_id)]
    end
  end

  def get_subscriber_by_email(email) when is_binary(email) do
    case fetch(:get, "subscribers", nil,
           query: [query: "lower(subscribers.email) = lower('#{escape_sql_literal(email)}')"]
         ) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, Jason.decode!(body)["data"]["results"] |> List.first()}

      reason ->
        log(:error, [:get_subscriber_by_email], reason)
        :error
    end
  end

  defp escape_sql_literal(value), do: String.replace(value, "'", "''")

  def create_subscriber(%User{email_confirmed_at: nil}) do
    {:ok, nil}
  end

  def create_subscriber(%User{} = user) do
    body = %{
      "email" => user.email,
      "name" => display_name(user),
      "status" => "enabled",
      "preconfirm_subscriptions" => true,
      "lists" => get_subscriber_lists(user)
    }

    case fetch(:post, "subscribers", body) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        data = Jason.decode!(body)["data"]

        with {:ok, _} <- Accounts.record_listmonk_subscriber(user, data["id"]), do: {:ok, data}

      {:ok, %Req.Response{status: 409, body: "{\"message\":\"E-mail already exists.\"}\n"}} ->
        case get_subscriber_by_email(user.email) do
          {:ok, %{"id" => listmonk_id} = subscriber} ->
            with {:ok, _} <- Accounts.record_listmonk_subscriber(user, listmonk_id),
                 do: {:ok, subscriber}

          _ ->
            :error
        end

      {:error, :not_configured} ->
        {:ok, nil}

      reason ->
        log(:error, [reason], body)
        {:error, :unknown}
    end
  end

  def update_subscriber(%User{deleted_at: deleted_at, listmonk_id: nil})
      when not is_nil(deleted_at) do
    {:ok, nil}
  end

  def update_subscriber(%User{deleted_at: deleted_at} = user) when not is_nil(deleted_at) do
    with {:ok, _} <- delete_subscriber(user),
         do: Accounts.record_listmonk_subscriber(user, nil)
  end

  def update_subscriber(%User{email_confirmed_at: nil, listmonk_id: nil}) do
    {:ok, nil}
  end

  def update_subscriber(%User{email_confirmed_at: nil} = user) do
    with {:ok, _} <- delete_subscriber(user),
         do: Accounts.record_listmonk_subscriber(user, nil)
  end

  # User isn't an existing Listmonk subscriber, create one.
  def update_subscriber(%User{listmonk_id: nil} = user) do
    create_subscriber(user)
  end

  # User is an existing Listmonk subscriber, update their details.
  def update_subscriber(%User{listmonk_id: listmonk_id} = user) when is_integer(listmonk_id) do
    case fetch(:get, "subscribers/#{listmonk_id}") do
      {:ok, %Req.Response{status: 200, body: body}} ->
        put_subscriber(user, listmonk_id, Jason.decode!(body)["data"])

      # Repair stale id: adopt the id the address resolves to, or create a new
      # subscriber if it doesn't resolve.
      reason ->
        log(:warning, [:update_subscriber, listmonk_id], reason)

        case get_subscriber_by_email(user.email) do
          {:ok, %{"id" => listmonk_id} = subscriber} ->
            with {:ok, user} <- Accounts.record_listmonk_subscriber(user, listmonk_id),
                 do: put_subscriber(user, listmonk_id, subscriber)

          {:ok, nil} ->
            create_subscriber(user)

          :error ->
            :error
        end
    end
  end

  defp put_subscriber(%User{} = user, listmonk_id, subscriber) do
    status = if subscriber["status"] == "blocklisted", do: "blocklisted", else: "enabled"

    body = %{
      "email" => user.email,
      "name" => display_name(user),
      "status" => status,
      "preconfirm_subscriptions" => true,
      "lists" => get_subscriber_lists(user)
    }

    case fetch(:put, "subscribers/#{listmonk_id}", body) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, Jason.decode!(body)["data"]}

      reason ->
        log(:error, [:update_subscriber, listmonk_id], reason)
        :error
    end
  end

  defp display_name(%{profile: %{display_name: name}}) when is_binary(name), do: name
  defp display_name(_), do: "_"

  @doc "Deletes the subscriber of a user, or of one who was deleted: anything with `listmonk_id` and `email`."
  def delete_subscriber(%{listmonk_id: nil}) do
    {:ok, nil}
  end

  def delete_subscriber(%{listmonk_id: listmonk_id, email: email}) when is_integer(listmonk_id) do
    with :error <- delete_subscriber_by_id(listmonk_id) do
      delete_subscriber_by_email(email)
    end
  end

  # Listmonk returns 400 when a subscriber isn't found. If the id is stale, the
  # address may still resolve to a different one. Delete it if so, otherwise the
  # subscriber has already been deleted.
  defp delete_subscriber_by_email(nil), do: {:ok, nil}

  defp delete_subscriber_by_email(email) do
    case get_subscriber_by_email(email) do
      {:ok, nil} -> {:ok, nil}
      {:ok, %{"id" => listmonk_id}} -> delete_subscriber_by_id(listmonk_id)
      :error -> :error
    end
  end

  defp delete_subscriber_by_id(listmonk_id) when is_integer(listmonk_id) do
    case fetch(:delete, "subscribers/#{listmonk_id}") do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, Jason.decode!(body)["data"]}

      reason ->
        log(:warning, [:delete_subscriber, listmonk_id], reason)
        :error
    end
  end

  def update_subscription(nil, _, _) do
    {:ok, nil}
  end

  def update_subscription(listmonk_id, action, list_id) when is_integer(listmonk_id) do
    body = %{
      "ids" => [listmonk_id],
      "action" => action,
      "target_list_ids" => [list_id],
      "status" => "confirmed"
    }

    case fetch(:put, "subscribers/lists", body) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        {:ok, Jason.decode!(body)["data"]}

      _ ->
        :error
    end
  end
end
