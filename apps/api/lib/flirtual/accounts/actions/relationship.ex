defmodule Flirtual.Accounts.Actions.Relationship do
  @moduledoc """
  Where the actor stands with another user: whether they blocked or matched them, how the actor
  answered them, and how far apart they are. How they liked the actor is only told to Premium
  users.
  """
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Flirtual.{Features, Matchmaking, Talkjs}
  alias Flirtual.Billing.Entitlement
  alias Flirtual.Matchmaking.{Block, LikesAndPasses}
  alias Flirtual.Profiles.{Profile, Separation}

  @impl true
  def run(input, _options, %{actor: actor}) do
    target_id = Ash.ActionInput.get_argument(input, :user_id)
    answers = answers_between(actor.id, target_id)
    mine = first_answer(answers, actor.id)
    theirs = first_answer(answers, target_id)
    matched = match?(%{type: :like}, mine) and match?(%{type: :like}, theirs)
    profiles = profiles(actor.id, target_id)

    {:ok,
     %{
       blocked: blocked?(actor.id, target_id),
       matched: matched,
       conversation_id: if(matched, do: Talkjs.new_conversation_id(actor.id, target_id)),
       type: mine && mine.type,
       kind:
         if(matched,
           do: Matchmaking.reduce_kind(mine.kind, theirs.kind),
           else: mine && Matchmaking.enabled_kind(mine.kind)
         ),
       liked_me:
         if(match?(%{type: :like}, theirs) and Entitlement.premium?(actor.entitlements),
           do: Matchmaking.enabled_kind(theirs.kind)
         ),
       prefers_my_gender: Matchmaking.Query.prefers_my_gender?(actor.id, target_id),
       time_diff:
         if(Features.timezones?(),
           do: Separation.time_difference(profiles[actor.id], profiles[target_id])
         ),
       distance: Separation.distance(profiles[actor.id], profiles[target_id])
     }}
  end

  defp answers_between(user_id, target_id) do
    LikesAndPasses
    |> Ash.Query.filter(
      (profile_id == ^user_id and target_id == ^target_id) or
        (profile_id == ^target_id and target_id == ^user_id)
    )
    |> Ash.read!(authorize?: false)
  end

  # A like before a pass, when someone answered in both modes.
  defp first_answer(answers, from_id) do
    answers
    |> Enum.filter(&(&1.profile_id == from_id))
    |> Enum.min_by(&(&1.type == :pass), fn -> nil end)
  end

  defp blocked?(user_id, target_id) do
    Block
    |> Ash.Query.filter(profile_id == ^user_id and target_id == ^target_id)
    |> Ash.exists?(authorize?: false)
  end

  defp profiles(user_id, target_id) do
    Profile
    |> Ash.Query.filter(user_id in ^[user_id, target_id])
    |> Ash.Query.load(:timezone)
    |> Ash.read!(authorize?: false)
    |> Map.new(&{&1.user_id, &1})
  end
end
