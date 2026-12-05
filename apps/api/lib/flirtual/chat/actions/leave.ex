defmodule Flirtual.Chat.Actions.Leave do
  @moduledoc """
  Leaves a conversation, which unmatches: the actor's like of the other person goes, and the
  conversation closes for both of them. The other person's like stays.
  """
  use Ash.Resource.Actions.Implementation

  import Ecto.Query

  alias Flirtual.Chat.Actions.Disband
  alias Flirtual.Chat.Participant
  alias Flirtual.Repo
  alias Flirtual.User.Profile.LikesAndPasses

  @impl true
  def run(%{arguments: %{id: conversation_id}}, _options, %{actor: actor}) do
    target_ids =
      Participant
      |> where([participant], participant.conversation_id == ^conversation_id)
      |> where([participant], participant.user_id != ^actor.id)
      |> select([participant], participant.user_id)
      |> Repo.all()

    Repo.transaction(fn ->
      Enum.each(target_ids, fn target_id ->
        {:ok, _} = LikesAndPasses.delete_all(profile_id: actor.id, target_id: target_id)
      end)

      Disband.disband(conversation_id)
    end)
    |> case do
      {:ok, :ok} -> :ok
      {:error, error} -> {:error, error}
    end
  end
end
