defmodule Flirtual.Matchmaking.LikesAndPasses.Respond do
  @moduledoc """
  Likes or passes on someone. Anyone the actor can see may be answered, whether or not they're in
  a queue: they get a completed prospect on the spot, so undo works the same, and leave the
  actor's other queue. Two likes make a match, of Homie Mode if either like was.
  """
  use Ash.Resource.Actions.Implementation

  import Ecto.Query

  require Ash.Query

  alias Flirtual.{Matchmaking, Repo, User}
  alias Flirtual.Matchmaking.{Block, LikesAndPasses, Prospect, Queue, Refused}
  alias Flirtual.Matchmaking.LikesAndPasses.Response

  @impl true
  def run(input, _opts, %{actor: user}) do
    %{target_id: target_id, type: type, kind: kind, source: source} = input.arguments

    with :ok <- check_kind(kind),
         {:ok, target} <- target(user, target_id),
         queue = Matchmaking.open_queue!(user.id, kind),
         :ok <- check_limits(user, queue, type),
         {:ok, _} <-
           Repo.transaction(fn ->
             case answer(user, target, type, kind, source) do
               {:ok, true} -> count(user, queue, type)
               {:ok, false} -> :ok
               {:error, error} -> Repo.rollback(error)
             end
           end) do
      Queue.Current.refill_if_due(user.id, kind)
      {:ok, response(user, target, type, kind)}
    end
  end

  @doc "The `matched` signal for a response that made a match."
  def matched(input, %Response{match: true} = response),
    do: %{user_id: actor_id(input), target_id: response.user_id, kind: response.match_kind}

  def matched(_input, _response), do: nil

  defp actor_id(input), do: input.context[:private][:actor].id

  defp check_kind(kind),
    do: if(Matchmaking.kind?(kind), do: :ok, else: refuse(:invalid_mode))

  defp target(%User{id: id}, id), do: refuse(:cannot_like_self)

  defp target(user, target_id) do
    blocked =
      Block
      |> Ash.Query.filter(
        (profile_id == ^user.id and target_id == ^target_id) or
          (profile_id == ^target_id and target_id == ^user.id)
      )
      |> Ash.exists?(authorize?: false)

    case if(blocked, do: :blocked, else: Repo.get(User, target_id)) do
      :blocked -> refuse(:blocked)
      nil -> refuse(:user_not_found)
      target -> {:ok, target}
    end
  rescue
    Ecto.Query.CastError -> refuse(:user_not_found)
  end

  defp check_limits(user, queue, type) do
    case Matchmaking.limit_reached(user, queue, type) do
      nil ->
        :ok

      reason when reason in [:out_of_likes, :out_of_browses] ->
        Matchmaking.schedule_reset_notification(user, Matchmaking.next_reset_at())
        refuse(reason)

      reason ->
        refuse(reason)
    end
  end

  # Whether this answer counts towards the daily limits: a new one does, and so does turning a
  # pass from Discover into a like from the likes list.
  defp answer(user, target, type, kind, source) do
    existing =
      LikesAndPasses
      |> Ash.Query.filter(profile_id == ^user.id and target_id == ^target.id and kind == ^kind)
      |> Ash.read_one!(authorize?: false)

    case {existing, source} do
      {nil, _} ->
        LikesAndPasses
        |> Ash.Changeset.for_create(:create, %{
          profile_id: user.id,
          target_id: target.id,
          type: type,
          kind: kind,
          source: source
        })
        |> Ash.create!(authorize?: false)

        complete(user, target, kind)
        {:ok, true}

      {%LikesAndPasses{type: :pass, source: was} = pass, :likes} when was != :likes ->
        Ash.update!(pass, %{type: type}, action: :answer_from_likes, authorize?: false)
        complete(user, target, kind)
        {:ok, type == :like}

      _ ->
        refuse(:already_responded)
    end
  end

  # The answered prospect is completed, made on the spot if they weren't queued, and the same
  # person leaves the actor's other queue, since an answer rules them out everywhere.
  defp complete(user, target, kind) do
    now = DateTime.utc_now()

    case Ash.read_one!(
           Ash.Query.filter(
             Prospect,
             profile_id == ^user.id and target_id == ^target.id and kind == ^kind
           ),
           authorize?: false
         ) do
      %Prospect{} = prospect ->
        Ash.update!(prospect, %{completed_at: now}, action: :complete, authorize?: false)

      nil ->
        Prospect
        |> Ash.Changeset.for_create(:queue, %{
          profile_id: user.id,
          target_id: target.id,
          kind: kind,
          position: Matchmaking.head_position(user.id, kind) - 1,
          completed_at: now
        })
        |> Ash.create!(authorize?: false)
    end

    Prospect
    |> Ash.Query.filter(profile_id == ^user.id and target_id == ^target.id and kind != ^kind)
    |> Ash.bulk_destroy!(:destroy, %{}, strategy: :atomic, authorize?: false)
  end

  defp count(user, queue, type) do
    counter = if type == :like, do: :likes_count, else: :passes_count

    {1, nil} =
      User
      |> where(id: ^user.id)
      |> Repo.update_all(inc: [{counter, 1}])

    Ash.update!(queue, %{counter: if(type == :like, do: :likes, else: :passes)},
      action: :count,
      authorize?: false
    )
  end

  defp response(user, target, type, kind) do
    opposite =
      if type == :like,
        do:
          LikesAndPasses
          |> Ash.Query.filter(
            profile_id == ^target.id and target_id == ^user.id and type == :like
          )
          |> Ash.Query.limit(1)
          |> Ash.read_one!(authorize?: false)

    match = not is_nil(opposite) and can_see?(user, target)

    %Response{
      user_id: target.id,
      match: match,
      match_kind: if(match, do: Matchmaking.reduce_kind(kind, opposite.kind))
    }
  end

  defp can_see?(user, target),
    do: match?({:ok, %{}}, Ash.get(Flirtual.Accounts.User, target.id, actor: user, error?: false))

  defp refuse(code), do: {:error, Refused.exception(code: code)}
end
