defmodule FlirtualWeb.SessionTest do
  @moduledoc "Signed-in sessions over HTTP: how long they last, signing out, and sudo."
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts
  import Phoenix.ConnTest
  import Plug.Conn

  require Ash.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Accounts.Token
  alias Flirtual.Repo

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    :ok
  end

  defp request(token, method, path, body \\ nil) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      build_conn()
      |> init_test_session(user_token: token)
      |> put_req_header("content-type", "application/json")
      |> dispatch(@endpoint, method, path, body && Jason.encode!(body))
    end)
  end

  defp expires_at(session) do
    Token
    |> Ash.Query.filter(jti == ^session.id)
    |> Ash.read_one!(authorize?: false)
    |> Map.fetch!(:expires_at)
  end

  defp expire_at!(session, at) do
    Token
    |> Ash.Query.filter(jti == ^session.id)
    |> Ash.bulk_update!(:slide, %{expires_at: at}, authorize?: false)
  end

  # Catches: signing out that only drops the cookie, so a copy of it still signs in.
  test "a session signed out of no longer signs in" do
    session = session!(user!())

    assert request(session.token, :delete, "/v1/session").status == 204
    assert request(session.token, :get, "/v1/session").status == 401
  end

  # Catches: the stored expiry not checked, so a session unused for 45 days lives on.
  test "a session left unused past its expiry no longer signs in" do
    session = session!(user!())
    expire_at!(session, DateTime.add(DateTime.utc_now(), -60))

    assert request(session.token, :get, "/v1/session").status == 401
  end

  # Catches: the expiry never moved, so a user is signed out 45 days after signing in however
  # often they come back.
  test "using a session moves its expiry 45 days on" do
    session = session!(user!())
    expire_at!(session, DateTime.add(DateTime.utc_now(), 2, :day))

    assert request(session.token, :get, "/v1/session").status == 200

    assert_in_delta DateTime.to_unix(expires_at(session)),
                    DateTime.to_unix(DateTime.add(DateTime.utc_now(), 45, :day)),
                    5
  end

  # Catches: sudo that keeps the admin's own session alive beside it, or a return that lands
  # somewhere other than the admin's own account.
  test "an admin acts as someone and returns to themselves" do
    admin = user!(tags: [:admin])
    target = user!()
    session = session!(admin)

    sudo = request(session.token, :post, "/v1/auth/sudo", %{user_id: target.id})
    assert %{"user" => %{"id" => acting_as}, "sudoer_id" => sudoer_id} = json_response(sudo, 200)
    assert {acting_as, sudoer_id} == {target.id, admin.id}
    assert request(session.token, :get, "/v1/session").status == 401

    sudo_token = get_session(sudo, "user_token")
    back = request(sudo_token, :delete, "/v1/auth/sudo")
    body = json_response(back, 200)
    assert {body["user"]["id"], body["sudoer_id"]} == {admin.id, nil}
    assert request(sudo_token, :get, "/v1/session").status == 401
  end
end
