defmodule Flirtual.Chat.Actions.Summaries do
  @moduledoc """
  `Flirtual.Chat.ConversationSummary`'s actions, run by whichever chat serves conversations:
  `Flirtual.Chat.Actions.Builtin` or `Flirtual.Chat.Actions.Talkjs`.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Chat
  alias Ash.Error.Query.NotFound
  alias Flirtual.Chat.Actions.{Builtin, Talkjs}
  alias Flirtual.Moderation.Report

  @impl true
  def run(%{action: %{name: name}, arguments: arguments}, _options, %{actor: actor}) do
    chat = if Chat.enabled?(), do: Builtin, else: Talkjs

    case name do
      :list -> chat.list(actor, arguments[:cursor], arguments[:started])
      :get -> chat.get(actor, arguments.conversation_id)
      :messages -> chat.messages(actor, arguments.conversation_id, arguments[:cursor])
      :mark_all_read -> chat.mark_all_read(actor)
      :observe -> observe(chat, actor, arguments.report_id)
    end
  end

  defp observe(chat, actor, report_id) do
    case Ash.get(Report, report_id, authorize?: false, error?: false) do
      {:ok, %Report{user_id: user_id, target_id: target_id}}
      when is_binary(user_id) and is_binary(target_id) ->
        chat.observe(actor, user_id, target_id)

      _missing ->
        {:error, NotFound.exception(resource: Report)}
    end
  end
end
