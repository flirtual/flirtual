defmodule Flirtual.Chat.Actions.Open do
  @moduledoc """
  Opens the conversation between two people, or reopens it after an unmatch. The match message
  is posted only when it wasn't already open, so matching twice doesn't repeat it.
  """
  use Ash.Resource.Actions.Implementation

  import Ecto.Query

  alias Flirtual.Chat
  alias Flirtual.Chat.{Broadcast, Conversation, Participant, Sequence}
  alias Flirtual.Chat.Actions.Send
  alias Flirtual.Repo

  @impl true
  def run(input, _options, _context) do
    %{user_ids: user_ids, kind: kind, with_match_message: match_message?} = input.arguments
    [first, second] = Enum.sort(user_ids)
    conversation_id = input.arguments[:id] || Chat.conversation_id(first, second)
    now = DateTime.utc_now()

    {:ok, message} =
      Repo.transaction(fn ->
        Repo.insert_all(
          Conversation,
          [%{id: conversation_id, kind: kind, seq: 0, created_at: now, updated_at: now}],
          on_conflict: [set: [kind: kind, updated_at: now]],
          conflict_target: :id
        )

        Sequence.lock!(conversation_id)

        open? =
          Participant
          |> where([participant], participant.conversation_id == ^conversation_id)
          |> where(
            [participant],
            participant.user_id in ^user_ids and is_nil(participant.left_at)
          )
          |> Repo.aggregate(:count) == length(user_ids)

        Repo.insert_all(
          Participant,
          Enum.map(
            user_ids,
            &%{conversation_id: conversation_id, user_id: &1, active_at: now, created_at: now}
          ),
          on_conflict: [set: [left_at: nil, active_at: now]],
          conflict_target: [:conversation_id, :user_id]
        )

        if not open? and match_message?,
          do:
            Send.insert!(conversation_id, %{
              system: true,
              kind: :match,
              text: Chat.match_message()
            })
      end)

    if message, do: Broadcast.message(message)
    Enum.each(user_ids, &Broadcast.conversation(&1, conversation_id))

    Chat.get_conversation(conversation_id,
      authorize?: false,
      load: [:participants, :last_message]
    )
  end
end
