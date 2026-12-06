defmodule FlirtualWeb.Authentication do
  @moduledoc """
  Who a request is from: the session its cookie holds (`Flirtual.Accounts.Sessions`), as
  `:session` and `:user` in its assigns.
  """
  import Plug.Conn

  alias Flirtual.Accounts
  alias Flirtual.Accounts.Sessions
  alias Flirtual.User
  alias Flirtual.User.Session
  alias Flirtual.Users

  # Where AshAuthentication keeps the `user` subject's token in the session.
  @token_key "user_token"
  @legacy_key "token"

  def fetch_current_session(conn, _options) do
    conn = conn |> fetch_session() |> convert_legacy()

    with token when is_binary(token) <- get_session(conn, @token_key),
         {:ok, user_id, claims} <- Sessions.authenticate(token),
         :ok <- Sessions.slide(claims),
         %Flirtual.User{} = user <- Users.get(user_id),
         {:ok, session} <- Session.maybe_update_activity(Sessions.to_legacy(claims, user)) do
      Sentry.Context.set_user_context(%{id: session.user.id})
      conn |> assign(:session, session) |> assign(:user, session.user)
    else
      _ -> conn |> assign(:session, nil) |> assign(:user, nil)
    end
  end

  @doc """
  Signs the user in on this connection, in a session of its own, recording the login by
  `method` from the device `device_id` names, if any; returns the session. Like
  `switch_token/2`, it ends the old session.
  """
  def sign_in(conn, %Flirtual.User{} = user, options) do
    {:ok, token, _claims} = Sessions.start(user.id)
    conn = switch_token(conn, %{__metadata__: %{token: token}})
    %{session: session} = conn.assigns

    record_login(conn, user.id, session.id, options[:method], options[:device_id])
    User.update_platforms(user)
    {session, conn}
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

    User.update_platforms(user)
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
  def put_actor(%{assigns: %{session: %{} = session}} = conn) do
    conn
    |> Ash.PlugHelpers.set_actor(session.user)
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
