defmodule FlirtualWeb.UnsubscribeController do
  use FlirtualWeb, :controller

  alias Flirtual.Accounts

  def get(conn, _) do
    conn
    |> put_status(:found)
    |> redirect(
      external:
        Application.fetch_env!(:flirtual, :frontend_origin)
        |> URI.merge("/settings/notifications")
        |> URI.to_string()
    )
  end

  def post(conn, %{"token" => token}) do
    case Accounts.unsubscribe(token) do
      :ok ->
        conn
        |> put_status(:ok)
        |> json(%{success: true})
        |> halt()

      {:error, _} ->
        conn
        |> put_status(:ok)
        |> json(%{success: false})
        |> halt()
    end
  end
end
