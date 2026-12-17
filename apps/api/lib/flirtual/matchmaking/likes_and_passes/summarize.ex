defmodule Flirtual.Matchmaking.LikesAndPasses.Summarize do
  @moduledoc """
  How many people wait on the actor's answer in each mode, and the avatars of the newest three:
  sharp with Premium, blurred without, so the list stays a Premium feature.
  """
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Flirtual.Accounts.User
  alias Flirtual.Billing.Entitlement
  alias Flirtual.Matchmaking
  alias Flirtual.Matchmaking.LikesAndPasses
  alias Flirtual.Matchmaking.LikesAndPasses.{Preview, Received}

  @thumbnails 3

  @impl true
  def run(_input, _opts, %{actor: user}) do
    likes =
      LikesAndPasses
      |> Ash.Query.filter(^Received.unanswered(user.id))
      |> Ash.Query.load(:passed)
      |> Ash.Query.select([:profile_id, :kind, :created_at])
      |> Ash.read!(authorize?: false)

    counts =
      likes
      |> Enum.map(&{&1.profile_id, Matchmaking.enabled_kind(&1.kind)})
      |> Enum.uniq()
      |> Enum.frequencies_by(&elem(&1, 1))

    {:ok,
     %Preview{
       love: Map.get(counts, :love, 0),
       friend: Map.get(counts, :friend, 0),
       thumbnails: thumbnails(likes, user)
     }}
  end

  defp thumbnails(likes, user) do
    variant = if Entitlement.premium?(user.entitlements), do: "icon", else: "blur"

    profile_ids =
      likes
      |> Enum.sort_by(&{&1.passed, -DateTime.to_unix(&1.created_at)})
      |> Enum.map(& &1.profile_id)
      |> Enum.uniq()
      |> Enum.take(@thumbnails)
      # The newest last, drawn on top.
      |> Enum.reverse()

    avatars =
      User
      |> Ash.Query.filter(id in ^profile_ids)
      |> Ash.Query.load(avatar_url: %{variant: variant})
      |> Ash.read!(authorize?: false)
      |> Map.new(&{&1.id, &1.avatar_url})

    Enum.map(profile_ids, &Map.fetch!(avatars, &1))
  end
end
