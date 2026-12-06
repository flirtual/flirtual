defmodule FlirtualWeb.DevController do
  @moduledoc "Routed only in dev: signing in as anyone."
  use FlirtualWeb, :controller

  alias Flirtual.{User, Users}
  alias FlirtualWeb.Authentication

  action_fallback(FlirtualWeb.FallbackController)

  # Signs in as anyone, then follows `next` (a path on this API).
  def login(conn, %{"user_id" => user_id} = params) do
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
