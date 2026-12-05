defmodule Flirtual.Matchmaking.LikesAndPasses.Summarize do
  @moduledoc """
  How many people wait on the actor's answer in each mode, and the avatars of the newest three:
  sharp with Premium, blurred without, so the list stays a Premium feature.
  """
  use Ash.Resource.Actions.Implementation

  import Ecto.Query

  require Ash.Query

  alias Flirtual.Billing.Entitlement
  alias Flirtual.Matchmaking.LikesAndPasses
  alias Flirtual.Matchmaking.LikesAndPasses.{Preview, Received}
  alias Flirtual.Repo
  alias Flirtual.User.Profile.Image

  @thumbnails 3

  @impl true
  def run(_input, _opts, %{actor: user}) do
    likes =
      LikesAndPasses
      |> Ash.Query.filter(^Received.unanswered(user.id))
      |> Ash.Query.load(:passed)
      |> Ash.Query.select([:profile_id, :kind, :created_at])
      |> Ash.read!(authorize?: false)

    counts = Enum.frequencies_by(likes, & &1.kind)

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

    first_images =
      Image
      |> where([image], image.profile_id in ^profile_ids)
      |> order_by([image], [image.profile_id, image.order])
      |> Repo.all()
      |> Enum.group_by(& &1.profile_id)

    Enum.map(profile_ids, fn profile_id ->
      first_images |> Map.get(profile_id, []) |> List.first() |> Image.url(variant)
    end)
  end
end
