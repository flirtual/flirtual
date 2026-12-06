defmodule FlirtualWeb.SessionTransferController do
  use FlirtualWeb, :controller

  import Plug.Conn
  import Phoenix.Controller

  alias Flirtual.Accounts.Sessions
  alias Flirtual.{User, Users}
  alias Flirtual.User.SessionTransfer
  alias FlirtualWeb.Authentication

  def consume(conn, %{"token" => token} = params) do
    next = next_url(params["next"])

    with session_id when is_binary(session_id) <- SessionTransfer.consume(token),
         {:ok, user_id} <- Sessions.take(session_id),
         %User{banned_at: nil} = user <- Users.get(user_id) do
      {_session, conn} = Authentication.sign_in(conn, user, method: :transfer)
      redirect(conn, external: next)
    else
      _ -> redirect(conn, external: next)
    end
  end

  defp next_url(next) do
    destination =
      case URI.parse(next || "") do
        %URI{path: "/" <> _ = path} = uri -> %URI{path: path, query: uri.query}
        _ -> %URI{path: "/"}
      end

    Application.fetch_env!(:flirtual, :frontend_origin)
    |> URI.merge(destination)
    |> to_string()
  end
end
