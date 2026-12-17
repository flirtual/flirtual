defmodule Flirtual.Matchmaking.LikesAndPasses.Undo do
  @moduledoc """
  Takes back the actor's last answer in a mode: the answer is forgotten, that person goes back to
  the head of the queue, and the answer stops counting towards today's limits. Once in a row,
  until the next answer.
  """
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Flirtual.{Matchmaking, Repo}
  alias Flirtual.Matchmaking.{LikesAndPasses, Queue, Refused}
  alias Flirtual.Matchmaking.LikesAndPasses.Undone

  @impl true
  def run(input, _opts, %{actor: user}) do
    kind = input.arguments.kind

    cond do
      not Matchmaking.kind?(kind) ->
        refuse(:invalid_mode)

      Matchmaking.queue(user.id, kind).undone ->
        refuse(:already_undone)

      prospect = Matchmaking.last_completed(user.id, kind) ->
        with_queue(undo(user, kind, prospect), user, kind)

      true ->
        refuse(:nothing_to_undo)
    end
  end

  @doc "The `users_unmatched` signal for an undo that ended a match."
  def users_unmatched(_input, %Undone{unmatched: true} = undone, actor),
    do: %{user_id: actor.id, target_id: undone.user_id}

  def users_unmatched(_input, _undone, _actor), do: nil

  defp undo(user, kind, prospect) do
    Repo.transaction(fn ->
      answer =
        LikesAndPasses
        |> Ash.Query.filter(
          profile_id == ^user.id and target_id == ^prospect.target_id and kind == ^kind
        )
        |> Ash.read_one!(authorize?: false)

      liked_back =
        LikesAndPasses
        |> Ash.Query.filter(
          profile_id == ^prospect.target_id and target_id == ^user.id and type == :like
        )
        |> Ash.exists?(authorize?: false)

      if answer, do: Ash.destroy!(answer, authorize?: false)

      Ash.update!(prospect, %{position: Matchmaking.head_position(user.id, kind) - 1},
        action: :restore,
        authorize?: false
      )

      user.id
      |> Matchmaking.open_queue!(kind)
      |> Ash.update!(
        %{counter: if(match?(%LikesAndPasses{type: :like}, answer), do: :likes, else: :passes)},
        action: :uncount,
        authorize?: false
      )

      unmatched = match?(%LikesAndPasses{type: :like}, answer) and liked_back

      %Undone{
        user_id: prospect.target_id,
        unmatched: unmatched,
        conversation_id:
          if(unmatched, do: Flirtual.Chat.conversation_id(user.id, prospect.target_id)),
        queue: nil
      }
    end)
  end

  defp with_queue({:ok, undone}, user, kind),
    do: {:ok, %{undone | queue: Queue.Current.state(user, kind)}}

  defp with_queue(error, _user, _kind), do: error

  defp refuse(code), do: {:error, Refused.exception(code: code)}
end
