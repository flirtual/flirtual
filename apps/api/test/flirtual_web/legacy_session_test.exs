defmodule FlirtualWeb.LegacySessionTest do
  @moduledoc """
  A session cookie minted before sessions moved to AshAuthentication (`test/fixtures`) still
  signs its user in, so the move logs nobody out.
  """
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts
  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Accounts.{LegacySession, Sessions, Token}
  alias Flirtual.Repo

  @endpoint FlirtualWeb.Endpoint
  @fixture "test/fixtures/legacy_session.json" |> File.read!() |> Jason.decode!()

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    :ok
  end

  defp legacy_session!(user, attrs \\ []) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Ash.Seed.seed!(
      LegacySession,
      Map.merge(
        %{
          id: Ash.UUID.generate(),
          user_id: user.id,
          hashed_token: Base.decode64!(@fixture["hashed_token"]),
          expire_at: DateTime.add(now, 3600),
          created_at: now,
          updated_at: now
        },
        Map.new(attrs)
      )
    )
  end

  # The old session's token, as the cookie holds it.
  defp token_from(cookie) do
    conn =
      build_conn()
      |> Map.put(:secret_key_base, @endpoint.config(:secret_key_base))
      |> put_req_header("cookie", "session=" <> cookie)
      |> FlirtualWeb.Session.call([])
      |> fetch_session()

    get_session(conn, "token")
  end

  defp read_session(cookie) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      build_conn()
      |> put_req_header("cookie", "session=" <> cookie)
      |> get("/v2/session")
    end)
  end

  # Catches: an old cookie no longer recognised, which would sign everyone out on deploy.
  test "an old session cookie still signs its user in" do
    user = user!()
    legacy_session!(user)

    conn = read_session(@fixture["cookie"])

    assert %{"user_id" => id} = json_response(conn, 200)
    assert id == user.id
  end

  # Catches: the conversion not kept in the cookie, so the old session is looked up again on
  # every request and its user is signed out once it expires.
  test "the cookie an old session is answered with signs in without the old session" do
    user = user!()
    legacy = legacy_session!(user)

    cookie = read_session(@fixture["cookie"]).resp_cookies["session"].value
    Ash.destroy!(legacy, authorize?: false)

    assert %{"user_id" => id} = cookie |> read_session() |> json_response(200)
    assert id == user.id
  end

  # Catches: a database that can't be read taken for a session that ended, which drops the cookie
  # and signs its user out for good.
  test "an old session that can't be looked up is an error, not signed out" do
    user = user!()
    legacy_session!(user)
    table = AshPostgres.DataLayer.Info.table(LegacySession)
    Repo.query!("ALTER TABLE #{table} RENAME TO unreachable")

    assert_raise Ash.Error.Unknown, fn -> read_session(@fixture["cookie"]) end
  end

  # Catches: a converted session given a fresh year, outliving the old one's limit.
  test "a converted session ends when the old one would have" do
    started_at = DateTime.utc_now() |> DateTime.add(-300, :day) |> DateTime.truncate(:second)
    legacy_session!(user!(), created_at: started_at)

    assert {:ok, _token, %{"exp" => exp}} =
             Sessions.from_legacy(token_from(@fixture["cookie"]))

    assert_in_delta exp, DateTime.to_unix(DateTime.add(started_at, 365, :day)), 5
  end

  # Catches: an old cookie that keeps converting long after signing out, or stops at once and
  # fails requests already sent with it.
  test "an old cookie keeps converting for an hour after its first conversion" do
    legacy = legacy_session!(user!())
    token = token_from(@fixture["cookie"])

    assert {:ok, _, _} = Sessions.from_legacy(token)
    assert {:ok, _, _} = Sessions.from_legacy(token)

    expire_at = Ash.get!(Flirtual.Accounts.LegacySession, legacy.id, authorize?: false).expire_at
    assert_in_delta DateTime.diff(expire_at, DateTime.utc_now()), 3600, 5
  end

  # Catches: an expired old session revived by the conversion.
  test "an expired old session signs nobody in" do
    user = user!()
    legacy_session!(user, expire_at: ~U[2020-01-01 00:00:00Z])

    assert read_session(@fixture["cookie"]).status == 404
  end

  # Catches: a converted session missing its start time or sign-in method.
  test "a converted session keeps when and how its user signed in" do
    user = user!()
    started_at = DateTime.utc_now() |> DateTime.add(-300, :day) |> DateTime.truncate(:second)
    legacy_session!(user, created_at: started_at, method: "discord")

    assert read_session(@fixture["cookie"]).status == 200

    assert [%Token{signed_in_at: signed_in_at, method: "discord"}] =
             Ash.read!(Token, authorize?: false)

    assert_in_delta DateTime.diff(signed_in_at, started_at), 0, 5
  end
end
