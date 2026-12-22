defmodule FlirtualWeb.RestAccessTest do
  @moduledoc "Who may call the REST actions ported from `/v1`, over HTTP as the app calls them."
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts
  import Phoenix.ConnTest
  import Plug.Conn

  alias AshRest.Domain.Info
  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Repo

  @endpoint FlirtualWeb.Endpoint

  # Every domain but the public ones, Catalog and Support.
  @signed_in_domains [
    Flirtual.Accounts,
    Flirtual.Profiles,
    Flirtual.Media,
    Flirtual.Connections,
    Flirtual.Chat,
    Flirtual.Moderation,
    Flirtual.Billing,
    Flirtual.Matchmaking,
    Flirtual.Search
  ]

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    :ok
  end

  # Catches: the config's count of accounts missing for a visitor, whose landing page shows it,
  # or counting something other than accounts.
  test "a visitor reads how many accounts exist" do
    user!()
    user!()
    :persistent_term.erase(Flirtual.Catalog.Config.UserCount)

    assert build_conn() |> get("/v2/config") |> json_response(200) |> Map.fetch!("user_count") ==
             2
  end

  # Catches: the banned check applied to public routes, so a banned user's app can't read the
  # config its banned page needs.
  test "a banned user reads the config" do
    user = user!()
    ban!(user)

    assert {200, _} = request(session!(user), :get, "/v2/config")
  end

  # Catches: a banned user let through to their own account's data, or kept from the only
  # things they may still do: appeal, and verify their age.
  test "a banned user only appeals or verifies their age" do
    user = user!()
    ban!(user)
    session = session!(user)

    assert {request(session, :get, "/v2/moderation/standings/#{user.id}"),
            request(session, :post, "/v2/moderation/appeals", %{message: String.duplicate("a", 20)}),
            request(session, :get, "/v2/users/#{user.id}/age-verification")} ==
             {{403, "account_banned"}, {201, nil}, {404, "not_found"}}
  end

  # Signing in starts here, before there is anyone to answer for.
  @for_visitors [{:post, "/v2/auth/passkey/options"}]

  # Catches: a route a visitor gets data from, or crashes on, now that access is up to each
  # resource's policies. Every path parameter is a real user's id, so a 404 means hidden rather
  # than missing. An index may answer with nothing in it, as its policy filters it.
  test "a visitor gets nothing from any route of the signed-in domains" do
    user = user!()

    answers =
      for domain <- @signed_in_domains,
          route <- Info.routes(domain),
          path = "/v2" <> String.replace(route.path, ~r/:\w+/, user.id),
          answer = visit(method(route.type), path),
          not refused?(answer),
          {route.type, path} not in @for_visitors,
          do: {route.type, path, answer}

    assert answers == []
  end

  # Catches: translation open to every signed-in user, each call spending on the LLM.
  test "only a moderator may translate" do
    session = session!(user!())

    assert request(session, :post, "/v2/moderation/translations", %{language: "de", text: "Hello"}) ==
             {403, "forbidden"}
  end

  # Catches: VRChat worlds still browsable on a brand that turned VRChat off.
  test "VRChat worlds are not found with VRChat turned off" do
    session = session!(user!())
    features = Application.fetch_env!(:flirtual, :features)
    Application.put_env(:flirtual, :features, Keyword.put(features, :vrchat?, false))
    on_exit(fn -> Application.put_env(:flirtual, :features, features) end)

    assert request(session, :get, "/v2/vrchat/worlds?category=spotlight") == {404, "not_found"}
  end

  # Catches: worlds listed for a category and a search at once, silently dropping one, or for
  # neither, as an empty page that looks like no results.
  test "VRChat worlds take a category or a search, not both or neither" do
    session = session!(user!())
    features = Application.fetch_env!(:flirtual, :features)
    Application.put_env(:flirtual, :features, Keyword.put(features, :vrchat?, true))
    on_exit(fn -> Application.put_env(:flirtual, :features, features) end)

    assert {request(session, :get, "/v2/vrchat/worlds?category=spotlight&search=club"),
            request(session, :get, "/v2/vrchat/worlds")} ==
             {{400, "category_invalid"}, {400, "category_invalid"}}
  end

  # Catches: VRChat turned on without an account to browse as answering with a 500 and an
  # error id, instead of saying VRChat is unavailable.
  test "VRChat worlds are unavailable without a VRChat account" do
    session = session!(user!())
    features = Application.fetch_env!(:flirtual, :features)
    Application.put_env(:flirtual, :features, Keyword.put(features, :vrchat?, true))
    on_exit(fn -> Application.put_env(:flirtual, :features, features) end)

    assert request(session, :get, "/v2/vrchat/worlds?category=spotlight") ==
             {503, "vrchat_unavailable"}
  end

  # Catches: a signed-out request still browsing VRChat as the shared account, its worlds then
  # filtered out to an empty page.
  test "VRChat worlds are refused before VRChat is asked, signed out" do
    features = Application.fetch_env!(:flirtual, :features)
    Application.put_env(:flirtual, :features, Keyword.put(features, :vrchat?, true))
    on_exit(fn -> Application.put_env(:flirtual, :features, features) end)

    conn =
      build_conn()
      |> put_req_header("accept", "application/json")
      |> get("/v2/vrchat/worlds?category=spotlight")

    assert conn.status == 401
  end

  # Jobs stay queued: a session's activity reindexes the user for search, which these bare users
  # don't have the rows for. Answers the status, and the first error's code if there is one.
  defp request(session, method, path, body \\ nil) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      conn =
        build_conn()
        |> init_test_session(user_token: session.token)
        |> put_req_header("accept", "application/json")
        |> put_req_header("content-type", "application/json")
        |> dispatch(@endpoint, method, path, body && Jason.encode!(body))

      case conn.resp_body && conn.resp_body != "" && Jason.decode!(conn.resp_body) do
        %{"errors" => [%{"code" => code} | _]} -> {conn.status, code}
        _ -> {conn.status, nil}
      end
    end)
  end

  # A crash is answered 500 in production; the test adapter raises it instead.
  defp visit(method, path) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      conn =
        build_conn()
        |> put_req_header("content-type", "application/json")
        |> dispatch(@endpoint, method, path, "{}")

      {conn.status, conn.resp_body != "" && Jason.decode!(conn.resp_body)}
    end)
  rescue
    error -> {500, error |> Exception.message() |> String.split("\n") |> Enum.take(3)}
  end

  defp refused?({200, []}), do: true
  defp refused?({200, %{"results" => []}}), do: true
  defp refused?({status, %{"errors" => [_ | _]}}), do: status in 400..499 or status == 503
  defp refused?(_answer), do: false

  defp method(:index), do: :get
  defp method(type), do: type
end
