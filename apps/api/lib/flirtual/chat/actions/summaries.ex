defmodule Flirtual.Chat.Actions.Summaries do
  @moduledoc """
  `Flirtual.Chat.ConversationSummary`'s actions, run by whichever chat serves conversations:
  `Flirtual.Chat.Actions.Builtin` or `Flirtual.Chat.Actions.Talkjs`.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Chat
  alias Flirtual.Chat.Actions.{Builtin, Talkjs}

  @impl true
  def run(%{action: %{name: name}, arguments: arguments}, _options, %{actor: actor}) do
    chat = if Chat.enabled?(), do: Builtin, else: Talkjs

    case name do
      :list -> chat.list(actor, arguments[:cursor])
      :get -> chat.get(actor, arguments.id)
      :leave -> chat.leave(actor, arguments.id)
      :mark_all_read -> chat.mark_all_read(actor)
      :observe -> chat.observe(actor, arguments.user_id, arguments.target_id)
    end
  end
end
