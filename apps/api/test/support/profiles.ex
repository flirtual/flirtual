defmodule Flirtual.Test.Profiles do
  @moduledoc "Users with a profile, as signup leaves them, for profile tests."

  alias Flirtual.Test.Accounts

  @doc """
  Inserts a user with a profile and returns them as a signed-in actor
  (`Flirtual.Test.Accounts.reload!/1`), visible unless `:status` says otherwise. Options:
  `:tags`, `:nsfw`, `:privacy` (a map of privacy settings), `:premium`, and `:profile` (a map of
  profile fields).
  """
  def insert_user(name, options \\ []) do
    Accounts.user!(
      email: "#{name}@profiles.test",
      slug: "profiles#{name}",
      status: Keyword.get(options, :status, :visible),
      tags: Keyword.get(options, :tags, []),
      preferences: %{nsfw: Keyword.get(options, :nsfw, false)},
      privacy: Keyword.get(options, :privacy, %{}),
      profile: Keyword.get(options, :profile, %{}),
      premium: Keyword.get(options, :premium, false)
    )
  end

  @doc "Makes two users a match: each has liked the other."
  def match(%{id: a}, %{id: b}) do
    for {profile_id, target_id} <- [{a, b}, {b, a}] do
      Ash.Seed.seed!(Flirtual.Matchmaking.LikesAndPasses, %{
        profile_id: profile_id,
        target_id: target_id,
        type: :like,
        kind: :love
      })
    end

    :ok
  end
end
