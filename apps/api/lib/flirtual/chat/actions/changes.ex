defmodule Flirtual.Chat.Actions.Changes do
  @moduledoc """
  Every message changed since a version, in order, tombstones included; or `reset: true` when
  more than 200 changed, for the client to start again from the latest page.
  """
  use Ash.Resource.Actions.Implementation

  import Ecto.Query

  alias Flirtual.Chat.Message
  alias Flirtual.Repo

  @sync_limit 200

  @impl true
  def run(input, _options, _context) do
    %{conversation_id: conversation_id, after_version: after_version} = input.arguments

    messages =
      Message
      |> where([message], message.conversation_id == ^conversation_id)
      |> where([message], message.version > ^after_version)
      |> order_by([message], asc: message.version)
      |> limit(^(@sync_limit + 1))
      |> Repo.all()

    if length(messages) > @sync_limit,
      do: {:ok, %{reset: true, messages: []}},
      else:
        {:ok,
         %{
           reset: false,
           messages: Ash.load!(messages, [:text, :reactions, :reply_to], authorize?: false)
         }}
  end
end
