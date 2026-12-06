defmodule FlirtualWeb.UsersRestTest do
  @moduledoc "Users over HTTP: finding one, and where the signed-in user stands with them."
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts, only: [session!: 1]
  import Flirtual.Test.Profiles
  import Phoenix.ConnTest

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Repo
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
end
