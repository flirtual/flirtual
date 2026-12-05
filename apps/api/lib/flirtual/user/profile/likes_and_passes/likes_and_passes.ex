defmodule Flirtual.User.Profile.LikesAndPasses do
  use Flirtual.Schema, primary_key: false

  import Ecto.Query

  alias Flirtual.{Repo, User}
  alias Flirtual.User.Profile.{Block, LikesAndPasses}

  schema "likes_and_passes" do
    belongs_to(:profile, Flirtual.User.Profile, references: :user_id, primary_key: true)
    belongs_to(:target, Flirtual.User.Profile, references: :user_id, primary_key: true)

    field(:type, Ecto.Enum, values: [:like, :pass])
    field(:kind, Ecto.Enum, values: [:love, :friend], primary_key: true)

    field(:source, Ecto.Enum,
      values: [:love, :friend, :direct, :likes, :unknown],
      default: :unknown
    )

    field(:opposite, :map, virtual: true)
    field(:match, :boolean, virtual: true)
    field(:passed, :boolean, virtual: true)

    timestamps(updated_at: false)
  end

  def matched?(
        %LikesAndPasses{
          opposite: %LikesAndPasses{} = opposite_item
        } = item
      ),
      do: matched?(item, opposite_item)

  def matched?(
        %LikesAndPasses{
          type: :like
        },
        %LikesAndPasses{
          type: :like
        }
      ),
      do: true

  def matched?(_, _), do: false

  def get(user: %User{id: user_id}, target: %User{id: target_id}, type: type),
    do: get(user_id: user_id, target_id: target_id, type: type)

  def get(user_id: user_id, target_id: target_id, type: type) do
    LikesAndPasses
    |> where(profile_id: ^user_id, target_id: ^target_id, type: ^type)
    |> with_opposite()
    |> order_by(:type)
    |> limit(1)
    |> Repo.one()
  end

  def get(user_id: user_id, target_id: target_id) do
    LikesAndPasses
    |> where(profile_id: ^user_id, target_id: ^target_id)
    |> with_opposite()
    |> order_by(:type)
    |> limit(1)
    |> Repo.one()
  end

  def get(user: %User{id: user_id}, target: %User{id: target_id}) do
    LikesAndPasses
    |> where(profile_id: ^user_id, target_id: ^target_id)
    |> with_opposite()
    |> order_by(:type)
    |> limit(1)
    |> Repo.one()
  end

  def match_exists?(user: %User{id: user_id}, target: %User{id: target_id}) do
    LikesAndPasses
    |> where(profile_id: ^user_id, target_id: ^target_id)
    |> with_opposite()
    # |> where([item], not is_nil(item.opposite_id))
    |> Repo.exists?()
  end

  def count_matches(profile_id: profile_id) do
    from(lap in LikesAndPasses,
      join: opposite in LikesAndPasses,
      on:
        opposite.profile_id == lap.target_id and opposite.target_id == lap.profile_id and
          opposite.type == :like,
      where: lap.profile_id == ^profile_id and lap.type == :like,
      select: count(lap.target_id, :distinct)
    )
    |> Repo.one()
  end

  defp unrequited(profile_id) do
    LikesAndPasses
    |> where(target_id: ^profile_id, type: :like)
    |> unanswered(profile_id)
    |> exclude_blocked()
    |> join(:left, [lap, _, _], user in User, on: lap.profile_id == user.id)
    |> where([_, _, _, user], user.status == :visible)
  end

  def list_unrequited(profile_id: profile_id, since: since) do
    unrequited_profile_ids(profile_id)
    |> where([lap], lap.created_at >= ^since)
    |> Repo.all()
  end

  defp unrequited_profile_ids(profile_id) do
    unrequited(profile_id)
    |> group_by([lap, response], [lap.profile_id, response.target_id])
    |> order_by([lap, response],
      asc: not is_nil(response.target_id),
      desc: max(lap.created_at),
      desc: lap.profile_id
    )
    |> select([lap], lap.profile_id)
  end

  defp responses(profile_id) do
    from(response in LikesAndPasses,
      where: response.profile_id == ^profile_id,
      group_by: response.target_id,
      select: %{
        target_id: response.target_id,
        answered:
          type(
            fragment(
              "bool_or(?)",
              response.type == :like or response.source == :likes or
                response.source == :unknown
            ),
            :boolean
          )
      }
    )
  end

  def unanswered(query, profile_id) do
    query
    |> join(:left, [lap], response in subquery(responses(profile_id)),
      on: lap.profile_id == response.target_id
    )
    |> where([_, response], is_nil(response.target_id) or not response.answered)
  end

  def exclude_blocked(query) do
    query
    |> join(:left, [lap, _], block in Block,
      on:
        (lap.profile_id == block.profile_id and lap.target_id == block.target_id) or
          (lap.profile_id == block.target_id and lap.target_id == block.profile_id)
    )
    |> where([lap, _, block], is_nil(block))
  end

  def with_opposite(query, options \\ []) do
    query
    |> join(:left, [lap], opposite in LikesAndPasses,
      on: lap.profile_id == opposite.target_id and lap.target_id == opposite.profile_id
    )
    |> select_merge([lap, opposite], %{
      opposite: opposite,
      match: not is_nil(opposite) and lap.type == :like and opposite.type == :like
    })
    |> order_by([lap, opposite], desc: opposite.type == :like)
    |> then(
      &case Keyword.get(options, nil) do
        nil -> &1
        true -> where(&1, [_, opposite], is_nil(opposite))
        false -> where(&1, [_, opposite], not is_nil(opposite))
      end
    )
  end

  defimpl Jason.Encoder do
    use Flirtual.Encoder,
      only: [
        :id,
        :profile_id,
        :target_id,
        :type,
        :opposite,
        :kind,
        :match,
        :created_at
      ]
  end
end
