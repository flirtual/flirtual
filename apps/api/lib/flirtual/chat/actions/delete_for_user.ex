defmodule Flirtual.Chat.Actions.DeleteForUser do
  @moduledoc """
  Deletes the conversations someone was in, inside their account's deletion, and returns who
  else was in each, for `Flirtual.Chat.announce_deleted_conversations/2` once it commits.
  """
  use Ash.Resource.Actions.Implementation

  import Ecto.Query

  alias Flirtual.Chat.{Conversation, Participant}
  alias Flirtual.Repo

  @impl true
  def run(%{arguments: %{user_id: user_id}}, _options, _context) do
    participants =
      Participant
      |> where(user_id: ^user_id)
      |> join(:inner, [participant], other in Participant,
        on: other.conversation_id == participant.conversation_id and other.user_id != ^user_id
      )
      |> select([participant, other], %{
        conversation_id: participant.conversation_id,
        user_id: other.user_id
      })
      |> Repo.all()

    conversation_ids = participants |> Enum.map(& &1.conversation_id) |> Enum.uniq()

    Conversation
    |> where([conversation], conversation.id in ^conversation_ids)
    |> Repo.delete_all()

    {:ok, participants}
  end
end
