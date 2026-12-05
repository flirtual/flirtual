defmodule FlirtualWeb.Authentication do
  @moduledoc """
  Who a request is from: the session its cookie holds (`Flirtual.Accounts.Sessions`), as
  `:session` and `:user` in its assigns.
  """
  import Plug.Conn

  alias Flirtual.Accounts.Sessions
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

  @doc "Signs the user in on this connection, in a session of its own; returns it."
  def sign_in(conn, user_id, options \\ []) do
    {:ok, token, claims} = Sessions.start(user_id, options)
    session = Sessions.to_legacy(claims, Users.get(user_id))

    conn =
      conn
      |> fetch_session()
      |> configure_session(renew: true)
      |> clear_session()
      |> put_session(@token_key, token)
      |> assign(:session, session)
      |> assign(:user, session.user)

    {session, conn}
  end

  @doc "Ends this connection's session and forgets its cookie."
  def sign_out(conn) do
    conn = fetch_session(conn)
    if token = get_session(conn, @token_key), do: Sessions.finish(token)

    conn
    |> clear_session()
    |> configure_session(drop: true)
    |> delete_resp_cookie("session")
  end

  @doc "Swaps this connection's session for a new one for `user_id`, ending the old one."
  def replace(conn, user_id, options \\ []) do
    old = get_session(conn, @token_key)
    {session, conn} = sign_in(conn, user_id, options)
    if old, do: Sessions.finish(old)
    {session, conn}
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
