defmodule FlirtualWeb.DevController do
  @moduledoc "Routed only in dev: signing in as anyone."
  use FlirtualWeb, :controller

  alias Flirtual.Accounts
  alias FlirtualWeb.Authentication

  action_fallback(FlirtualWeb.FallbackController)

  # Signs in as anyone, then follows `next` (a path on this API).
  def login(conn, %{"user_id" => user_id} = params) do
    case Accounts.get_user(user_id, authorize?: false, not_found_error?: false) do
      {:ok, %Accounts.User{}} ->
        conn = Authentication.sign_in(conn, user_id, method: :magic)

        next =
          case params["next"] do
            "/" <> _ = path -> path
            _ -> "/api/rest/users/#{user_id}?include=profile"
          end

        redirect(conn, to: next)

      _ ->
        {:error, {:not_found, :user_not_found, %{user_id: user_id}}}
    end
  end
end
