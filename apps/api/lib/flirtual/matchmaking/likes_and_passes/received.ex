defmodule Flirtual.Matchmaking.LikesAndPasses.Received do
  @moduledoc """
  Likes the actor hasn't answered: from visible people, outside any block. A pass from Discover
  doesn't count as an answer, so they can still be liked back from the list.
  """
  use Ash.Resource.Preparation

  require Ash.Query

  import Ash.Expr

  alias Flirtual.Data.Gender
  alias Flirtual.Matchmaking
  alias Flirtual.Matchmaking.LikesAndPasses

  @impl true
  # Without an actor the policy refuses the read.
  def prepare(query, _opts, %{actor: nil}), do: query

  def prepare(query, _opts, %{actor: actor}) do
    query
    |> Ash.Query.filter(^unanswered(actor.id))
    |> then(fn query ->
      case query.arguments do
        %{kind: kind} when not is_nil(kind) -> Ash.Query.filter(query, kind in ^counted_as(kind))
        _ -> query
      end
    end)
    |> as_likes_without_homie_mode()
    |> then(fn query ->
      case query.arguments do
        %{gender: gender} when not is_nil(gender) ->
          Ash.Query.filter(
            query,
            fragment("? && ?::text[]", profile.genders, ^gender_ids(gender))
          )

        _ ->
          query
      end
    end)
    |> Ash.Query.sort(passed: :asc, created_at: :desc, profile_id: :desc)
  end

  @doc "Likes someone is waiting to answer."
  def unanswered(user_id), do: expr(target_id == ^user_id and ^waiting())

  @doc "Whether a like is still waiting for whoever it's for to answer."
  def waiting do
    expr(
      type == :like and not blocked and exists(profile.user, status == :visible) and
        not exists(
          LikesAndPasses,
          profile_id == parent(target_id) and target_id == parent(profile_id) and
            (type == :like or source in [:likes, :unknown])
        )
    )
  end

  defp counted_as(kind),
    do: Enum.filter(Matchmaking.all_kinds(), &(Matchmaking.enabled_kind(&1) == kind))

  defp as_likes_without_homie_mode(query) do
    if Flirtual.Features.homie_mode?(),
      do: query,
      else: Ash.Query.after_action(query, &as_likes/2)
  end

  defp as_likes(_query, likes) do
    {:ok,
     likes
     |> Enum.map(&%{&1 | kind: Matchmaking.enabled_kind(&1.kind)})
     |> Enum.uniq_by(& &1.profile_id)}
  end

  defp gender_ids(gender) do
    gender = to_string(gender)

    Gender.all()
    |> Enum.filter(&(&1.alias_of == gender or &1.id == gender))
    |> Enum.map(& &1.id)
  end
end
