defmodule Flirtual.Moderation.Report.ConversationId do
  @moduledoc "The id of the conversation between a report's two people, while both have accounts."
  use Ash.Resource.Calculation

  @impl true
  def load(_query, _options, _context), do: [:user_id, :target_id]

  @impl true
  def calculate(reports, _options, _context) do
    Enum.map(reports, fn
      %{user_id: user_id, target_id: target_id}
      when is_binary(user_id) and is_binary(target_id) ->
        Flirtual.Chat.conversation_id(user_id, target_id)

      _report ->
        nil
    end)
  end
end
