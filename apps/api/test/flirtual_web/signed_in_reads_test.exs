defmodule FlirtualWeb.SignedInReadsTest do
  @moduledoc "Reads the app makes on every signed-in page, as it makes them: over HTTP, with a session."
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts
  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Repo

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    user = user!()
    %{user: user, session: session!(user)}
  end

  # Catches: the user JSON loading something its resources no longer define, which fails the
  # whole read.
  test "a user reads their own account", %{user: user, session: session} do
    assert %{"id" => id} = session |> get_json("/v1/users/#{user.id}") |> json_response(200)
    assert id == user.id
  end

  # Catches: a generic action's struct result reaching Jason unconverted.
  test "the likes preview answers as plain JSON", %{session: session} do
    assert session |> get_json("/api/rest/likes/preview") |> json_response(200) ==
             %{"love" => 0, "friend" => 0, "thumbnails" => []}
  end

  # Catches: a blank `search`, as the Mod Queue sends it, cast to nil and crashing the search.
  test "the Mod Queue loads with a blank search" do
    moderator = user!(tags: [:moderator])
    session = session!(moderator)

    for path <- ["/api/rest/reports?search=", "/api/rest/moderation-events?search="] do
      assert %{"results" => []} = session |> get_json(path) |> json_response(200), path
    end
  end

  # Jobs stay queued: a session's activity reindexes the user for search, which these bare users
  # don't have the rows for.
  defp get_json(session, path) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      build_conn()
      |> init_test_session(user_token: session.token)
      |> put_req_header("accept", "application/json")
      |> get(path)
    end)
  end
end
