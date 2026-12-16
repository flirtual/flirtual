defmodule FlirtualWeb.LiveDashboardAuth do
  import Phoenix.LiveView

  alias Flirtual.Accounts.Sessions
  alias Flirtual.Accounts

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
         {:ok, %{tags: tags}} <-
           Accounts.get_user(user_id, authorize?: false, not_found_error?: false),
         true <- :debugger in tags do
      {:cont, socket}
    else
      _ -> {:halt, redirect(socket, to: "/")}
    end
  end
end
