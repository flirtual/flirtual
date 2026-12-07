defmodule Flirtual.Media.Image.Preparations.InWorld do
  @moduledoc """
  Limits a world's images to the 50 visible profiles that most recently added one, leaving
  out the actor and anyone blocked either way, newest first.
  """
  use Ash.Resource.Preparation

  import Ecto.Query

  require Ash.Query

  alias Flirtual.{LegacyShortUUID, Repo}

  @profiles 50

  @impl true
  def prepare(query, _options, %{actor: %Flirtual.Accounts.User{id: actor_id}}) do
    Ash.Query.before_action(query, fn query ->
      profile_ids = profile_ids(query.arguments.world_id, actor_id)

      query
      |> Ash.Query.filter(profile_id in ^profile_ids)
      |> Ash.Query.sort(created_at: :desc)
    end)
  end

  def prepare(query, _options, _context), do: Ash.Query.filter(query, false)

  defp profile_ids(world_id, actor_id) do
    {:ok, actor_uuid} = LegacyShortUUID.dump(actor_id)
    actor_id = Ecto.UUID.load!(actor_uuid)

    from(image in "profile_images",
      join: user in "users",
      on: user.id == image.profile_id,
      left_join: block in "blocks",
      on:
        (block.profile_id == type(^actor_id, Ecto.UUID) and
           block.target_id == image.profile_id) or
          (block.profile_id == image.profile_id and block.target_id == type(^actor_id, Ecto.UUID)),
      where: image.world_id == ^world_id,
      where: image.profile_id != type(^actor_id, Ecto.UUID),
      where: user.status == "visible",
      where: is_nil(block.profile_id),
      group_by: image.profile_id,
      order_by: [desc: max(image.created_at)],
      limit: @profiles,
      select: type(image.profile_id, Ecto.UUID)
    )
    |> Repo.all()
  end
end
