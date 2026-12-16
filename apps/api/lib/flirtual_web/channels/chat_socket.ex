defmodule FlirtualWeb.ChatSocket do
  use Phoenix.Socket

  alias Flirtual.{Accounts, Chat}
  alias Flirtual.Chat.{Broadcast, SocketToken}

  channel("user:*", FlirtualWeb.UserChannel)
  channel("conversation:*", FlirtualWeb.ConversationChannel)

  @impl true
  def connect(%{"token" => token}, socket, _connect_info) when is_binary(token) do
    with true <- Chat.enabled?(),
         {:ok, user_id} <- SocketToken.verify(token),
         {:ok, %{banned_at: nil, deactivated_at: nil}} <-
           Accounts.get_user(user_id, authorize?: false, not_found_error?: false) do
      {:ok, assign(socket, :user_id, user_id)}
    else
      _ -> :error
    end
  end

  def connect(_, _, _), do: :error

  @impl true
  def id(socket), do: Broadcast.socket_id(socket.assigns.user_id)

  def allowed_origin?(%URI{} = uri) do
    origin =
      %URI{scheme: uri.scheme, host: uri.host, port: uri.port}
      |> URI.to_string()
      |> String.downcase()

    origin in FlirtualWeb.Endpoint.get_origins()
  end
end
