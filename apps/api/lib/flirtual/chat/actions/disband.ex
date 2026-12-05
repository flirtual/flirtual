defmodule Flirtual.Chat.Actions.Disband do
  @moduledoc """
  Closes a conversation for both people (`disband`, or `unmatch` by who was in it): both leave
  it with nothing unread, and their open clients close it.
  """
  use Ash.Resource.Actions.Implementation

  import Ecto.Query

  alias Flirtual.Chat
  alias Flirtual.Chat.{Broadcast, Participant}
  alias Flirtual.Repo

  @impl true
  def run(%{action: %{name: :unmatch}, arguments: arguments}, _options, _context),
    do: disband(Chat.conversation_id(arguments.user_id, arguments.target_id))

  def run(%{arguments: %{id: conversation_id}}, _options, _context), do: disband(conversation_id)

  @doc "Closes the conversation for both people."
  def disband(conversation_id) do
    {_, user_ids} =
      Participant
      |> where([participant], participant.conversation_id == ^conversation_id)
      |> where([participant], is_nil(participant.left_at))
      |> select([participant], participant.user_id)
      |> Repo.update_all(set: [left_at: DateTime.utc_now(), unread_count: 0])

    if user_ids != [] do
      Broadcast.closed(conversation_id)
      Enum.each(user_ids, &Broadcast.conversation(&1, conversation_id, false))
    end

    :ok
  end
end
