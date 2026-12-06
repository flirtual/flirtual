defmodule FlirtualWeb.UsersController do
  use FlirtualWeb, :controller

  require Logger

  import Plug.Conn
  import Phoenix.Controller
  import FlirtualWeb.Utilities

  alias Flirtual.{Accounts, Policy, User}

  alias FlirtualWeb.AshJSON

  action_fallback(FlirtualWeb.FallbackController)

  def get(conn, %{"user_id" => user_id}) do
    case Accounts.get_user(user_id,
           actor: conn.assigns[:session].user,
           load: AshJSON.user_load(),
           not_found_error?: false
         ) do
      {:ok, %Accounts.User{} = user} -> json_with_etag(conn, AshJSON.render(user))
      {:ok, nil} -> {:error, {:not_found, :user_not_found, %{user_id: user_id}}}
    end
  end

  def get_relationship(conn, %{"user_id" => user_id}) do
    conn
    |> json_with_etag(
      Policy.transform(conn, User.Relationship.get(conn.assigns[:session].user[:id], user_id))
    )
  end
end
