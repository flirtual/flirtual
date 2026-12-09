defmodule FlirtualWeb.SessionController do
  use FlirtualWeb, :controller
  require Logger

  import Plug.Conn
  import Phoenix.Controller
  import Ecto.Changeset
  import FlirtualWeb.Utilities
  import Flirtual.Utilities.Changeset

  alias Flirtual.{Features, IpAddress, Jwt, Policy, Turnstile, User, Users}
  alias Flirtual.User.{Login, Session, Verification}

  action_fallback(FlirtualWeb.FallbackController)

  def get(conn, _) do
    with :ok <- Policy.can(conn, :read, conn.assigns[:session]) do
      conn |> json_with_etag(Policy.transform(conn, conn.assigns[:session]))
    end
  end

  @fifteen_minutes 900_000

  def login(%Plug.Conn{} = conn, params) do
    if Features.login?(:email),
      do: password_login(conn, params),
      else: {:error, {:forbidden, :email_login_disabled}}
  end

  defp password_login(conn, params) do
    ip = get_conn_ip(conn)

    case ExRated.check_rate("login:#{IpAddress.normalize(ip)}", @fifteen_minutes, 5) do
      {:ok, _} ->
        with true <- Turnstile.valid?(params["captcha"]),
             {:ok, attrs} <-
               cast_arbitrary(
                 %{
                   login: :string,
                   password: :string,
                   device_id: :string
                 },
                 params
               )
               |> validate_required([:login, :password])
               |> update_change(:login, &String.trim/1)
               |> apply_action(:update),
             %User{deleted_at: nil} = user <-
               Users.get_by_login_and_password(
                 attrs[:login],
                 attrs[:password]
               ) do
          leaked_password = Flirtual.LeakedPasswords.leaked?(attrs[:password])

          if Login.needs_verification?(user, conn) do
            with login_id when is_binary(login_id) <-
                   Verification.send_verification(conn, user, attrs[:device_id]) do
              conn
              |> put_status(:accepted)
              |> json(%{
                login_id: login_id,
                email: user.email,
                leaked_password: leaked_password
              })
            else
              {:error, code} ->
                {:error, {:unauthorized, code}}
            end
          else
            with {%Session{} = session, conn} <-
                   create(conn, user, method: :password, device_id: attrs[:device_id]) do
              conn
              |> put_status(:created)
              |> json(Policy.transform(conn, %{session | leaked_password: leaked_password}))
            end
          end
        else
          false ->
            {:error, {:unauthorized, :turnstile_invalid}}

          _ ->
            login = String.trim(params["login"] || "")
            user = Users.get_by_username(login) || Users.get_by_email(login)

            Login.log_login_attempt(conn, user && user.id, nil,
              method: :password,
              device_id: params["device_id"]
            )

            {:error, {:unauthorized, :invalid_credentials}}
        end

      {:error, _} ->
        login = String.trim(params["login"] || "")
        user = Users.get_by_email(login) || Users.get_by_username(login)
        if user, do: Login.untrust(user.id)
        {:error, {:unauthorized, :login_rate_limit}}
    end
  end

  def resend_verification(conn, %{"login_id" => login_id}) do
    with {:ok, login_id} <- Verification.resend_verification(login_id) do
      conn
      |> put_status(:ok)
      |> json(%{login_id: login_id})
    else
      {:error, code} ->
        {:error, {:unauthorized, code}}
    end
  end

  def verify(conn, %{"login_id" => login_id, "code" => code}) do
    with %Login{user_id: user_id} <- Login.get(login_id),
         %User{deleted_at: nil} = user <- Users.get(user_id),
         :ok <- Verification.verify(login_id, code) do
      session = Session.create(user)

      Login.verify(login_id, session.id)
      User.update_platforms(user)

      conn =
        conn
        |> fetch_session()
        |> renew_session()
        |> assign(:session, session)
        |> put_session(:token, session.token)

      conn
      |> put_status(:created)
      |> json(Policy.transform(conn, session))
    else
      nil ->
        {:error, {:unauthorized, :verification_invalid_code}}

      %User{} ->
        {:error, {:unauthorized, :verification_invalid_code}}

      {:error, :verification_rate_limit} ->
        with %Login{user_id: user_id} <- Login.get(login_id) do
          Login.untrust(user_id)
        end

        {:error, {:unauthorized, :verification_rate_limit}}

      {:error, _} ->
        {:error, {:unauthorized, :verification_invalid_code}}
    end
  end

  def magic_login(conn, %{"token" => token}) do
    with {:ok, claims} <-
           Joken.verify_and_validate(Jwt.config("magic-login", 30 * 24 * 60 * 60), token),
         %User{} = user <- Users.get(claims["sub"]),
         {%Session{} = session, conn} <- create(conn, user, method: :magic) do
      conn
      |> put_status(:created)
      |> json(Policy.transform(conn, session))
    else
      _ ->
        {:error, {:unauthorized, :invalid_token}}
    end
  end

  def sudo(conn, %{"user_id" => user_id}) do
    session = conn.assigns[:session]

    user =
      if(session.user.id === user_id,
        do: session.user,
        else: Users.get(user_id)
      )

    cond do
      is_nil(user) or Policy.cannot?(conn, :sudo, user) ->
        {:error, {:forbidden, :missing_permission, %{user_id: user_id}}}

      not is_nil(user.deleted_at) ->
        {:error, {:conflict, :account_deleted}}

      true ->
        with {:ok, session} <-
               session |> Session.sudo(user) do
          conn
          |> assign(:session, session)
          |> then(&json(&1, Policy.transform(&1, session)))
        end
    end
  end

  def revoke_sudo(conn, _) do
    session = conn.assigns[:session]

    if is_nil(session.sudoer_id) do
      {:error, {:bad_request, :missing_permission}}
    else
      with {:ok, session} <-
             session |> Session.sudo(nil) do
        conn
        |> assign(:session, session)
        |> json(Policy.transform(conn, session))
      end
    end
  end

  def create(conn, user, opts \\ [])

  def create(%Plug.Conn{} = conn, %User{deleted_at: deleted_at} = user, opts)
      when not is_nil(deleted_at) do
    Login.log_login_attempt(conn, user.id, nil, opts)
    {:error, {:unauthorized, :invalid_credentials}}
  end

  def create(%Plug.Conn{} = conn, %User{} = user, opts) do
    session = Session.create(user)

    Login.log_login_attempt(conn, user.id, session.id, opts)
    User.update_platforms(user)

    conn =
      conn
      |> fetch_session()
      |> renew_session()
      |> assign(:session, session)
      |> put_session(:token, session.token)

    {session, conn}
  end

  def delete(%Plug.Conn{} = conn, _params) do
    conn |> logout() |> resp(:no_content, "") |> halt()
  end

  def logout(conn) do
    token = get_session(conn, :token)
    token && Session.delete(token: token)

    conn
    |> clear_session()
    |> configure_session(drop: true)
    |> delete_resp_cookie("session")
  end

  defp renew_session(conn) do
    conn
    |> configure_session(renew: true)
    |> clear_session()
  end

  def fetch_current_session(conn, _) do
    with token when not is_nil(token) <- get_session(conn, :token),
         %Session{} = session <- Session.get(token: token),
         {:ok, session} <- Session.maybe_update_activity(session),
         %User{deleted_at: nil} = user <- session.user do
      Sentry.Context.set_user_context(%{
        id: user.id
      })

      conn
      |> assign(:session, session)
      |> assign(:user, user)
    else
      _ ->
        conn
        |> assign(:session, nil)
        |> assign(:user, nil)
    end
  end
end
