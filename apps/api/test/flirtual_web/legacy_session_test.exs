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
  alias Flirtual.Repo
  alias Flirtual.User.Session

  @endpoint FlirtualWeb.Endpoint
  @fixture "test/fixtures/legacy_session.json" |> File.read!() |> Jason.decode!()

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    :ok
  end

  defp legacy_session!(user, attrs \\ []) do
    Repo.insert!(
      struct!(
        %Session{
          user_id: user.id,
          hashed_token: Base.decode64!(@fixture["hashed_token"]),
          expire_at: DateTime.add(DateTime.utc_now(), 3600) |> DateTime.truncate(:second)
        },
        attrs
      )
    )
  end

  defp read_session(cookie) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      build_conn()
      |> put_req_header("cookie", "session=" <> cookie)
      |> get("/v1/session")
    end)
  end

  # Catches: an old cookie no longer recognised, which would sign everyone out on deploy.
  test "an old session cookie still signs its user in" do
    user = user!()
    legacy_session!(user)

    conn = read_session(@fixture["cookie"])

    assert %{"user" => %{"id" => id}} = json_response(conn, 200)
    assert id == user.id
  end

  # Catches: an expired old session revived by the conversion.
  test "an expired old session signs nobody in" do
    user = user!()
    legacy_session!(user, expire_at: ~U[2020-01-01 00:00:00Z])

    assert read_session(@fixture["cookie"]).status == 401
  end
end
