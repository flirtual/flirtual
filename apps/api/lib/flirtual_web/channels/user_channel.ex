defmodule FlirtualWeb.UserChannel do
  use Phoenix.Channel

  alias Flirtual.{Accounts, Chat}

  @unread_limit 100

  @impl true
  def join("user:" <> user_id, _params, %{assigns: %{user_id: user_id}} = socket) do
    {:ok, unread(user_id), socket}
  end

  def join(_, _, _), do: {:error, %{reason: "not_found"}}

  @impl true
  def handle_in("unread", _params, socket) do
    {:reply, {:ok, unread(socket.assigns.user_id)}, socket}
  end

  defp unread(user_id) do
    ids =
      user_id
      |> Chat.list_unread!(actor: Accounts.get_actor!(user_id), query: [limit: @unread_limit + 1])
      |> Enum.map(& &1.conversation_id)

    %{unread: Enum.take(ids, @unread_limit), complete: length(ids) <= @unread_limit}
  end
end
