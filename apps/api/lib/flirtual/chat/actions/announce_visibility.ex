defmodule Flirtual.Chat.Actions.AnnounceVisibility do
  @moduledoc """
  Tells everyone who shares a conversation with someone whose visibility changed, so their
  unread state counts it, or stops counting it, while that person is hidden.
  """
  use Ash.Resource.Actions.Implementation

  import Ecto.Query

  alias Flirtual.Chat.{Broadcast, Participant}
  alias Flirtual.Repo

  @impl true
  def run(%{arguments: %{user_id: user_id}}, _options, _context) do
    Participant
    |> where([participant], participant.user_id == ^user_id and is_nil(participant.left_at))
    |> join(:inner, [participant], other in Participant,
      on:
        other.conversation_id == participant.conversation_id and
          other.user_id != participant.user_id
    )
    |> select([_, other], {other.conversation_id, other.user_id, other.unread_count > 0})
    |> Repo.all()
    |> Enum.each(fn
      {conversation_id, other_id, true} ->
        Broadcast.conversation(other_id, conversation_id)

      {conversation_id, other_id, false} ->
        Broadcast.conversation(other_id, conversation_id, false)
    end)
  end
end
