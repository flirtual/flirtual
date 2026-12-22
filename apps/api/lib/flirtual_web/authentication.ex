defmodule FlirtualWeb.Authentication do
  @moduledoc """
  Who a request is from: the session its cookie holds (`Flirtual.Accounts.Sessions`), as
  `:session` (its `id`, `user_id`, and the `sudoer_id` of an admin acting as its user) and
  `:user`, a `Flirtual.Accounts.User` with what policies read of an actor loaded, in its assigns.
  """
  import Plug.Conn

  alias Flirtual.Accounts
  alias Flirtual.Accounts.Sessions

  # Where AshAuthentication keeps the `user` subject's token in the session.
  @token_key "user_token"
  @legacy_key "token"

  @actor_load Accounts.User.actor_load()

  # Coming back after this long marks the user active again.
  @away_seconds 3600

  def fetch_current_session(conn, _options) do
    conn = conn |> fetch_session() |> convert_legacy()

    with token when is_binary(token) <- get_session(conn, @token_key),
         {:ok, user_id, claims} <- Sessions.authenticate(token),
         :ok <- Sessions.slide(claims, origin: session_origin(conn, claims["sudoer"])),
         {:ok, %Accounts.User{deleted_at: nil} = user} <- Accounts.get_actor(user_id),
         {:ok, user} <- keep_active(user, claims["sudoer"]),
         {:ok, user} <- record_region(user, conn, claims["sudoer"]) do
      Sentry.Context.set_user_context(%{id: user.id})

      conn
      |> assign(:session, %{id: claims["jti"], user_id: user.id, sudoer_id: claims["sudoer"]})
      |> assign(:user, user)
    else
      _ -> conn |> assign(:session, nil) |> assign(:user, nil) |> assign_ended_session()
    end
  end

  # Deleting an account ends the session, but a retry still needs its id to find the stored response.
  defp assign_ended_session(conn) do
    token = get_session(conn, @token_key)
    assign(conn, :ended_session_id, token && Sessions.id(token))
  end

  defp session_origin(_conn, sudoer_id) when is_binary(sudoer_id), do: nil
  defp session_origin(conn, nil), do: FlirtualWeb.Utilities.origin(conn)

  # An admin acting as someone isn't them coming back.
  defp keep_active(user, sudoer_id) when is_binary(sudoer_id), do: {:ok, user}

  defp keep_active(%{exact_active_at: %DateTime{} = active_at} = user, nil) do
    if DateTime.diff(DateTime.utc_now(), active_at) < @away_seconds,
      do: {:ok, user},
      else: Accounts.return_user(user, load: @actor_load, authorize?: false)
  end

  defp keep_active(user, nil),
    do: Accounts.return_user(user, load: @actor_load, authorize?: false)

  defp record_region(user, _conn, sudoer_id) when is_binary(sudoer_id), do: {:ok, user}

  defp record_region(user, conn, nil) do
    case {FlirtualWeb.Utilities.get_conn_region(conn), user.regions} do
      {region, _} when region in [nil, "Unknown", "Tor"] -> {:ok, user}
      {region, [region | _]} -> {:ok, user}
      {region, _} -> Accounts.record_region(user, region, load: @actor_load)
    end
  end

  @doc """
  Signs the user in on this connection, in a session of its own, recording the login by
  `method` from the device `device_id` names, if any. Like `switch_token/2`, it ends the old
  session.
  """
  def sign_in(conn, user_id, options) do
    {:ok, token, _claims} = Sessions.start(user_id)
    conn = switch_token(conn, %{__metadata__: %{token: token}})
    record_login(conn, user_id, conn.assigns.session.id, options[:method], options[:device_id])
    conn
  end

  @doc """
  Stores the session an action signed its user into, from the `token` in the record's metadata
  (an `AshRest` route's `on_success`), and records the login: the one waiting on a code that the
  record's `login_id` metadata names, or a new one by `method` (or the provider its `method`
  metadata names) from the device its `device_id` names, if any. Like `switch_token/2`, it ends the old session. An action that may
  answer without signing in answers with a union; only its `user` member signs in.
  """
  def put_token(conn, %Ash.Union{type: :user, value: user}, method),
    do: put_token(conn, user, method)

  def put_token(conn, %Ash.Union{}, _method), do: conn

  def put_token(conn, %{__metadata__: metadata} = user, method) do
    conn = switch_token(conn, user)
    %{session: session, user: user} = conn.assigns

    if login_id = metadata[:login_id] do
      login_id |> Accounts.get_login!() |> Accounts.verify_login!(session.id)
    else
      record_login(conn, user.id, session.id, metadata[:method] || method, metadata[:device_id])
    end

    conn
  end

  @doc """
  Stores the session an action switched to, from the `token` in the record's metadata, without
  recording a login: an admin acting as someone isn't them signing in. It renews the cookie and
  ends the old session; the rest of the request, its answer included, is the new session's.
  """
  def switch_token(conn, %{__metadata__: %{token: token}}) do
    conn = fetch_session(conn)
    if old = get_session(conn, @token_key), do: Sessions.finish(old)

    conn
    |> configure_session(renew: true)
    |> clear_session()
    |> put_session(@token_key, token)
    |> fetch_current_session([])
    |> put_actor()
  end

  @doc "Forgets the cookie of a session an action ended (an `AshRest` route's `on_success`)."
  def drop_token(conn, _result) do
    conn
    |> fetch_session()
    |> clear_session()
    |> configure_session(drop: true)
    |> delete_resp_cookie("session")
  end

  @doc """
  Makes the signed-in user the actor for the Ash domains, with the session they came from as
  `session` in the actions' context. Without one, there is no actor.
  """
  def put_actor(%{assigns: %{session: %{} = session, user: user}} = conn) do
    conn
    |> Ash.PlugHelpers.set_actor(user)
    |> Ash.PlugHelpers.update_context(&Map.put(&1 || %{}, :session, session))
  end

  def put_actor(conn), do: conn

  @doc "Records a sign-in attempt for `user_id`, if any, from where `conn` came from."
  def record_login(conn, user_id, session_id, method, device_id \\ nil) do
    Accounts.record_login!(
      %{
        user_id: user_id,
        session_id: session_id,
        status: if(session_id, do: :successful, else: :failed),
        method: method,
        device_id: device_id
      },
      context: FlirtualWeb.Utilities.origin(conn)
    )
  end

  defp convert_legacy(conn) do
    case {get_session(conn, @legacy_key), get_session(conn, @token_key)} do
      {legacy, nil} when is_binary(legacy) ->
        case Sessions.from_legacy(legacy) do
          {:ok, token, _claims} ->
            conn |> delete_session(@legacy_key) |> put_session(@token_key, token)

          _ ->
            delete_session(conn, @legacy_key)
        end

      _ ->
        conn
    end
  end
end
