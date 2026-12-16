defmodule FlirtualWeb.SessionTransferController do
  use FlirtualWeb, :controller

  import Plug.Conn
  import Phoenix.Controller

  alias Flirtual.Accounts
  alias Flirtual.Accounts.{Sessions, SessionTransfer}
  alias FlirtualWeb.Authentication

  def consume(conn, %{"token" => token} = params) do
    next = next_url(params["next"])

    with {:ok, session_id} <- SessionTransfer.redeem(token),
         {:ok, user_id} <- Sessions.take(session_id),
         {:ok, %{banned_at: nil, deleted_at: nil}} <-
           Accounts.get_user(user_id, authorize?: false, not_found_error?: false) do
      conn = Authentication.sign_in(conn, user_id, method: :transfer)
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
