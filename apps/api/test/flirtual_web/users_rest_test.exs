defmodule FlirtualWeb.UsersRestTest do
  @moduledoc "Users over HTTP: finding one, where the signed-in user stands with them, and their own account."
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts, only: [session!: 1]
  import Flirtual.Test.Profiles
  import Phoenix.ConnTest
  import Plug.Conn

  require Ecto.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Repo, User}
  alias Flirtual.Moderation.Event
  alias Flirtual.User.Profile.LikesAndPasses

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    :ok
  end

  defp get_as(user, path) do
    build_conn()
    |> init_test_session(user_token: session!(user).token)
    |> get(path)
  end

  defp patch_as(user, path, body) do
    build_conn()
    |> init_test_session(user_token: session!(user).token)
    |> put_req_header("content-type", "application/json")
    |> patch(path, Jason.encode!(body))
  end

  defp error(conn),
    do: json_response(conn, conn.status)["errors"] |> hd() |> Map.take(["code", "fields"])

  defp years_ago(years), do: Date.add(Date.utc_today(), -round(years * 365.25))

  defp like(%{id: profile_id}, %{id: target_id}) do
    Repo.insert!(%LikesAndPasses{
      profile_id: profile_id,
      target_id: target_id,
      type: :like,
      kind: :love
    })
  end

  describe "by slug" do
    # Catches: the slug ignored, so some other user comes back.
    test "finds the user it names" do
      [me, them] = [insert_user("me"), insert_user("them")]

      assert json_response(get_as(me, "/api/rest/users/by-slug/profilesthem"), 200)["id"] ==
               them.id

      assert get_as(me, "/api/rest/users/by-slug/profilesnobody").status == 404
    end
  end

  describe "relationship" do
    # Catches: a match not told, or told without the conversation to open.
    test "tells a match, with its conversation" do
      [me, them] = [insert_user("me"), insert_user("them")]
      match(me, them)

      body = json_response(get_as(me, "/api/rest/users/#{them.id}/relationship"), 200)

      assert {body["matched"], body["type"], body["kind"], is_binary(body["conversation_id"])} ==
               {true, "like", "love", true}
    end

    # Catches: who liked you told to everyone, when it's what Premium pays for.
    test "tells who liked you only to Premium users" do
      [free, premium, them] = [
        insert_user("free"),
        insert_user("premium", premium: true),
        insert_user("them")
      ]

      like(them, free)
      like(them, premium)

      assert {json_response(get_as(free, "/api/rest/users/#{them.id}/relationship"), 200)[
                "liked_me"
              ],
              json_response(get_as(premium, "/api/rest/users/#{them.id}/relationship"), 200)[
                "liked_me"
              ]} == {nil, "love"}
    end
  end

  describe "updating" do
    # Catches: a username saved without checking it's free and well formed.
    test "takes a free, well-formed username, and refuses others" do
      [me, _them] = [insert_user("me"), insert_user("them")]
      path = "/api/rest/users/#{me.id}"

      assert {error(patch_as(me, path, %{slug: "profilesthem"})),
              error(patch_as(me, path, %{slug: "no spaces"})),
              json_response(patch_as(me, path, %{slug: "new_name"}), 200)["slug"]} ==
               {%{"code" => "has_already_been_taken", "fields" => ["slug"]},
                %{"code" => "has_invalid_format", "fields" => ["slug"]}, "new_name"}
    end

    # Catches: a form step saved without a field it requires.
    test "refuses a form that leaves out a field it requires" do
      me = insert_user("me")

      conn = patch_as(me, "/api/rest/users/#{me.id}", %{required: ["born_at"]})

      assert {conn.status, error(conn)["fields"]} == {400, ["born_at"]}
    end

    # Catches: a birthday from before anyone living, or from last week, accepted.
    test "refuses a birthday nobody using the app could have" do
      me = insert_user("me")

      assert error(patch_as(me, "/api/rest/users/#{me.id}", %{born_at: "1890-05-01"})) ==
               %{"code" => "invalid_age", "fields" => ["born_at"]}
    end

    # Catches: an underage birthday that isn't acted on, or is lost when it is.
    test "bans someone whose birthday makes them under 18, keeping it" do
      me = insert_user("me")
      born_at = years_ago(15)

      conn = patch_as(me, "/api/rest/users/#{me.id}", %{born_at: Date.to_iso8601(born_at)})
      user = Repo.get!(User, me.id)

      assert {conn.status, error(conn)["code"], user.born_at, is_nil(user.banned_at)} ==
               {403, "banned_underage", born_at, false}
    end

    # Catches: someone who signed up under 18 and later turned it going unnoticed.
    test "flags someone who was under 18 when they signed up" do
      me = insert_user("me")

      Repo.update_all(Ecto.Query.where(User, id: ^me.id),
        set: [created_at: DateTime.add(DateTime.utc_now(), -730, :day)]
      )

      conn = patch_as(me, "/api/rest/users/#{me.id}", %{born_at: Date.to_iso8601(years_ago(19))})

      assert {conn.status, Repo.get_by!(Event, user_id: me.id).type} ==
               {200, :flagged_registered_underage}
    end

    # Catches: anyone able to change someone else's account.
    test "is only for the user themselves" do
      [me, them] = [insert_user("me"), insert_user("them")]

      assert patch_as(me, "/api/rest/users/#{them.id}", %{slug: "stolen"}).status in [403, 404]
      assert Repo.get!(User, them.id).slug == "profilesthem"
    end
  end

  describe "devices and announcements" do
    # Catches: a token added again each time the app starts, so pushes arrive twice.
    test "a push token is kept once" do
      me = Flirtual.Test.Accounts.user!()
      body = %{type: "fcm", token: "device-token"}

      for _ <- 1..2,
          do: assert(patch_as(me, "/api/rest/users/#{me.id}/push-tokens", body).status == 200)

      assert Repo.get!(User, me.id).fcm_tokens == ["device-token"]
    end

    # Catches: dismissing one announcement losing the others, or their order.
    test "removing news keeps the rest, in order" do
      me = insert_user("me")
      Repo.update_all(Ecto.Query.where(User, id: ^me.id), set: [news: ["a", "b", "c"]])

      assert patch_as(me, "/api/rest/users/#{me.id}/news/remove", %{news: ["b"]}).status == 200
      assert Repo.get!(User, me.id).news == ["a", "c"]
    end

    # Catches: the badge count never cleared, or cleared without saying so.
    test "the push count resets" do
      me = insert_user("me")
      Repo.update_all(Ecto.Query.where(User, id: ^me.id), set: [push_count: 4])

      assert patch_as(me, "/api/rest/users/#{me.id}/push-count/reset", %{}).status == 200
      assert Repo.get!(User, me.id).push_count == 0
    end
  end
end
