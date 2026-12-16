defmodule Flirtual.Chat.Actions.Observe do
  @moduledoc """
  Succeeds when the actor may read the conversation between two people as an observer, an
  admin while a report between them is unreviewed; it is read over the channel.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Chat
  alias Flirtual.Chat.Writer

  @impl true
  def run(%{arguments: %{user_id: user_id, target_id: target_id}}, _options, %{actor: actor}) do
    case Chat.get_conversation(Chat.conversation_id(user_id, target_id),
           actor: actor,
           load: [:role]
         ) do
      {:ok, %{role: :observer}} -> :ok
      _ -> Writer.error(:missing_permission)
    end
  end
end
