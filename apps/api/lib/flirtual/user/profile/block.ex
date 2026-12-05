defmodule Flirtual.User.Profile.Block do
  use Flirtual.Schema

  import Ecto.Query

  alias Flirtual.{Repo, User}
  alias Flirtual.User.Profile.Block

  @derive {Jason.Encoder, only: [:profile_id, :target_id, :created_at]}

  schema "blocks" do
    belongs_to(:profile, Flirtual.User.Profile, references: :user_id)
    belongs_to(:target, Flirtual.User.Profile, references: :user_id)

    timestamps(updated_at: false)
  end

  def exists?(user: %User{id: user_id}, target: %User{id: target_id}) do
    Block
    |> where(profile_id: ^user_id, target_id: ^target_id)
    |> Repo.exists?()
  end

  def exists?(user_id: user_id, target_id: target_id) do
    Block
    |> where(profile_id: ^user_id, target_id: ^target_id)
    |> Repo.exists?()
  end

  def between?(user_id, target_id) do
    Block
    |> where(
      [block],
      (block.profile_id == ^user_id and block.target_id == ^target_id) or
        (block.profile_id == ^target_id and block.target_id == ^user_id)
    )
    |> Repo.exists?()
  end

  def count_blocked_by(user_id: user_id) do
    Block
    |> where(target_id: ^user_id)
    |> Repo.aggregate(:count)
  end
end
