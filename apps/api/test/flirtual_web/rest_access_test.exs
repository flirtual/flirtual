defmodule FlirtualWeb.RestAccessTest do
  @moduledoc "Who may call the REST actions ported from `/v1`, over HTTP as the app calls them."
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
    :ok
  end

  # Catches: the count left out of the public Catalog's policy, so the landing page gets a 401.
  test "a visitor reads how many accounts exist" do
    user!()
    user!()

    assert build_conn() |> get("/api/rest/config/user-count") |> json_response(200) == 2
  end

  # Catches: the banned check applied to public routes, so a banned user's app can't read the
  # config its banned page needs.
  test "a banned user reads the config" do
    user = user!()
    ban!(user)

    assert request(session!(user), :get, "/api/rest/config") == 200
  end

  # Catches: translation open to every signed-in user, each call spending on the LLM.
  test "only a moderator may translate" do
    session = session!(user!())

    assert request(session, :post, "/api/rest/translations", %{language: "de", text: "Hello"}) ==
             403
  end

  # Catches: VRChat worlds still browsable on a brand that turned VRChat off.
  test "VRChat worlds are not found with VRChat turned off" do
    session = session!(user!())
    features = Application.fetch_env!(:flirtual, :features)
    Application.put_env(:flirtual, :features, Keyword.put(features, :vrchat?, false))
    on_exit(fn -> Application.put_env(:flirtual, :features, features) end)

    assert request(session, :get, "/api/rest/vrchat-worlds/spotlight") == 404
  end

  # Jobs stay queued: a session's activity reindexes the user for search, which these bare users
  # don't have the rows for.
  defp request(session, method, path, body \\ nil) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      build_conn()
      |> init_test_session(token: session.token)
      |> put_req_header("accept", "application/json")
      |> put_req_header("content-type", "application/json")
      |> dispatch(@endpoint, method, path, body && Jason.encode!(body))
      |> Map.fetch!(:status)
    end)
  end
end
