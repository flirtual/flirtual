defmodule FlirtualWeb.SessionController do
  @moduledoc """
  `GET /v1/session`, the session as the watch decodes it, until it moves onto the generated
  client; and, in dev only, signing in as anyone.
  """
  use FlirtualWeb, :controller

  import FlirtualWeb.Utilities

  alias Flirtual.{Policy, User, Users}
  alias FlirtualWeb.Authentication

  action_fallback(FlirtualWeb.FallbackController)

  def get(conn, _) do
    with :ok <- Policy.can(conn, :read, conn.assigns[:session]) do
      conn |> json_with_etag(Policy.transform(conn, conn.assigns[:session]))
    end
  end

  # Routed only in dev: signs in as anyone, then follows `next` (a path on this API).
  def dev_login(conn, %{"user_id" => user_id} = params) do
    case Users.get(user_id) do
      %User{} = user ->
        {_session, conn} = Authentication.sign_in(conn, user, method: :magic)

        next =
          case params["next"] do
            "/" <> _ = path -> path
            _ -> "/api/rest/users/#{user_id}?include=profile"
          end

        redirect(conn, to: next)

      nil ->
        {:error, {:not_found, :user_not_found, %{user_id: user_id}}}
    end
  end
end
