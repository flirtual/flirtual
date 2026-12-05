defmodule FlirtualWeb.UnsubscribeController do
  use FlirtualWeb, :controller

  alias Flirtual.{Accounts, User, Users}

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
    with %User{} = user <- Users.get_by_unsubscribe_token(token),
         # The token stands in for the user, so there's no actor to authorize.
         {:ok, _} <-
           Accounts.update_email_notifications(
             Ash.get!(Accounts.EmailNotifications, user.id, authorize?: false),
             %{
               matches: false,
               messages: false,
               likes: false,
               reminders: false,
               newsletter: false
             },
             authorize?: false
           ) do
      conn
      |> put_status(:ok)
      |> json(%{success: true})
      |> halt()
    else
      _ ->
        conn
        |> put_status(:ok)
        |> json(%{success: false})
        |> halt()
    end
  end
end
