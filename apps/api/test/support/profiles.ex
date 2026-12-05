defmodule Flirtual.Test.Profiles do
  @moduledoc "Users with a profile, as signup leaves them, for profile tests."

  alias Flirtual.{Entitlement, Repo, User, Users}
  alias Flirtual.User.Preferences
  alias Flirtual.User.Profile

  @doc """
  Inserts a user with a profile and returns them as a signed-in actor, as `Users.get/1` loads
  them, visible unless `:status` says otherwise. Options: `:tags`, `:nsfw`, `:privacy` (a map of privacy settings), `:premium`, and
  `:profile` (a map of profile fields).
  """
  def insert_user(name, options \\ []) do
    user =
      Repo.insert!(%User{
        email: "#{name}@profiles.test",
        slug: "profiles#{name}",
        status: Keyword.get(options, :status, :visible),
        tags: Keyword.get(options, :tags, [])
      })

    Repo.insert!(%Preferences{user_id: user.id, nsfw: Keyword.get(options, :nsfw, false)})

    Repo.insert!(
      struct!(
        Preferences.Privacy,
        Map.put(Keyword.get(options, :privacy, %{}), :preferences_id, user.id)
      )
    )

    Repo.insert!(
      struct!(Profile, Map.put(Keyword.get(options, :profile, %{}), :user_id, user.id))
    )

    Repo.insert!(%Profile.Preferences{profile_id: user.id})

    if Keyword.get(options, :premium, false) do
      Repo.insert!(%Entitlement{
        user_id: user.id,
        plan_id: "lifetime",
        kind: :one_time,
        store: :promotional
      })
    end

    Users.get(user.id)
  end

  @doc "Makes two users a match: each has liked the other."
  def match(%User{id: a}, %User{id: b}) do
    for {profile_id, target_id} <- [{a, b}, {b, a}] do
      Repo.insert!(%Profile.LikesAndPasses{
        profile_id: profile_id,
        target_id: target_id,
        type: :like,
        kind: :love
      })
    end

    :ok
  end
end
