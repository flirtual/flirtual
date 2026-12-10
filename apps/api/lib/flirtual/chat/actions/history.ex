defmodule Flirtual.Chat.Actions.History do
  @moduledoc """
  A page of a conversation's messages, oldest first, with whether older ones remain. Deleted
  messages are left out; `changes` carries their tombstones.
  """
  use Ash.Resource.Actions.Implementation

  import Ecto.Query

  alias Flirtual.Chat.Message
  alias Flirtual.Repo

  @page_size 30

  @impl true
  def run(input, _options, _context) do
    %{conversation_id: conversation_id} = input.arguments
    before = input.arguments[:before]
    from = input.arguments[:from]
    limit = input.arguments[:limit] || @page_size

    messages =
      conversation_id
      |> visible()
      |> then(&if(before, do: where(&1, [message], message.seq < ^before), else: &1))
      |> then(&if(from, do: where(&1, [message], message.seq >= ^from), else: &1))
      |> order_by([message], desc: message.seq)
      |> limit(^(limit + 1))
      |> Repo.all()

    more =
      length(messages) > limit or
        (is_integer(from) and
           conversation_id |> visible() |> where([message], message.seq < ^from) |> Repo.exists?())

    {:ok,
     %{
       messages:
         messages
         |> Enum.take(limit)
         |> Enum.reverse()
         |> Ash.load!([:text, :reactions, :reply_to], authorize?: false),
       more: more
     }}
  end

  defp visible(conversation_id) do
    Message
    |> where([message], message.conversation_id == ^conversation_id)
    |> where([message], is_nil(message.deleted_at))
  end
end
