defmodule Flirtual.Connections.ConnectionPolicyTest do
  @moduledoc """
  Who sees and changes which connection, viewer × owner. Written from the rules before the move
  to Ash (`Flirtual.Connection.Policy` and `Flirtual.User.Policy`'s `:connections`), except
  that matches no longer see Google and Apple, which only log in.
  """
  use ExUnit.Case, async: false

  require Ash.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Connections.Connection
  alias Flirtual.{Repo, User, Users}
  alias Flirtual.User.Profile.LikesAndPasses

  @all [:apple, :discord, :google, :meta, :vrchat]

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})

    owner = insert_user("owner")

    for type <- @all do
      Repo.insert!(%Flirtual.Connection{
        user_id: owner.id,
        type: type,
        uid: "#{type}-uid",
        display_name: "#{type}-name"
      })
    end

    viewers = %{
      owner: owner,
      moderator: insert_user("moderator", tags: [:moderator]),
      match: insert_user("match"),
      liked_by_owner: insert_user("likedbyowner"),
      liker: insert_user("liker"),
      mutual_pass: insert_user("mutualpass"),
      stranger: insert_user("stranger"),
      anonymous: nil
    }

    respond(owner, viewers.match, :like)
    respond(viewers.match, owner, :like)
    respond(owner, viewers.liked_by_owner, :like)
    respond(viewers.liker, owner, :like)
    respond(owner, viewers.mutual_pass, :pass)
    respond(viewers.mutual_pass, owner, :pass)

    %{owner: owner, viewers: Map.new(viewers, fn {name, user} -> {name, reload(user)} end)}
  end

  # {viewer, types they see, the bug the row catches}
  @reads [
    {:owner, @all, "a user can't see their own connections in settings"},
    {:moderator, @all, "moderators lose connections they review duplicates with"},
    {:match, [:discord, :meta, :vrchat],
     "a match sees Google and Apple, which only log in (today's user JSON sends them)"},
    {:liked_by_owner, [], "a one-sided like counts as a match"},
    {:liker, [], "a like from them, unreturned, counts as a match"},
    {:mutual_pass, [], "passes count as likes for matching"},
    {:stranger, [], "anyone signed in sees anyone's connections"},
    {:anonymous, [], "connections are public"}
  ]

  for {viewer, expected, bug} <- @reads do
    test "#{viewer} reads #{inspect(expected)}: else #{bug}", %{owner: owner, viewers: viewers} do
      assert visible_types(owner, viewers[unquote(viewer)]) == unquote(expected)
    end
  end

  # {viewer, may unlink, the bug the row catches}
  @unlinks [
    {:owner, true, "a user can't remove their own connection"},
    {:moderator, false, "a moderator removes someone's login method"},
    {:match, false, "a match removes your connection"},
    {:anonymous, false, "anyone removes connections"}
  ]

  for {viewer, allowed, bug} <- @unlinks do
    test "#{viewer} #{if allowed, do: "may", else: "may not"} unlink: else #{bug}",
         %{owner: owner, viewers: viewers} do
      discord = connection(owner, :discord)

      assert Ash.can?({discord, :unlink}, viewers[unquote(viewer)]) == unquote(allowed)
    end
  end

  test "no actor moves or removes someone else's connection directly: else anyone steals an account",
       %{owner: owner, viewers: viewers} do
    discord = connection(owner, :discord)

    refute Ash.can?({discord, :transfer}, viewers.stranger)
    refute Ash.can?({discord, :transfer}, viewers.owner)
    refute Ash.can?({discord, :remove}, viewers.owner)
    refute Ash.can?({discord, :remove}, viewers.moderator)
  end

  test "only AshOban runs revoke: else anyone has a grant revoked", %{viewers: viewers} do
    refute Ash.can?({Connection, :revoke_grant}, viewers.owner)
    refute Ash.can?({Connection, :revoke_grant}, viewers.moderator)
  end

  defp visible_types(owner, viewer) do
    Connection
    |> Ash.Query.filter(user_id == ^owner.id)
    |> Ash.read!(actor: viewer)
    |> Enum.map(& &1.type)
    |> Enum.sort()
  end

  defp connection(owner, type) do
    Connection
    |> Ash.Query.filter(user_id == ^owner.id and type == ^type)
    |> Ash.read_one!(authorize?: false)
  end

  defp insert_user(name, attrs \\ []) do
    user =
      Repo.insert!(
        struct(
          %User{
            email: "#{name}@connections.test",
            slug: "connections#{name}",
            status: :visible,
            password_hash: "x"
          },
          attrs
        )
      )

    Repo.insert_all(Flirtual.User.Profile, [
      %{user_id: user.id, updated_at: DateTime.truncate(DateTime.utc_now(), :second)}
    ])

    user
  end

  defp respond(%User{id: profile_id}, %User{id: target_id}, type) do
    Repo.insert!(%LikesAndPasses{
      profile_id: profile_id,
      target_id: target_id,
      type: type,
      kind: :love
    })
  end

  defp reload(nil), do: nil
  defp reload(%User{id: id}), do: Users.get(id, [])
end
