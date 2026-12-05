defmodule FlirtualWeb.LiveDashboardAuth do
  import Phoenix.LiveView

  alias Flirtual.Accounts.Sessions
  alias Flirtual.{User, Users}

  def on_mount(:require_debugger, _params, _session, socket) do
    if connected?(socket) do
      verify_debugger(socket)
    else
      {:cont, socket}
    end
  end

  defp verify_debugger(socket) do
    with %{"user_token" => token} <- get_connect_info(socket, :session),
         {:ok, user_id, _claims} <- Sessions.authenticate(token),
         %User{tags: tags} <- Users.get(user_id, []),
         true <- :debugger in tags do
      {:cont, socket}
    else
      _ -> {:halt, redirect(socket, to: "/")}
    end
  end
end
