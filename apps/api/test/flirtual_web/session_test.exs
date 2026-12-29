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

    signed_out = request(session.token, :delete, "/v2/session")
    assert {signed_out.status, get_session(signed_out, "user_token")} == {204, nil}
    assert request(session.token, :get, "/v2/session").status == 404
  end

  # Catches: a database that can't be read answering as signed out, which sends everyone to the
  # login page whenever it restarts.
  test "a session that can't be checked is an error, not signed out" do
    session = session!(user!())
    table = AshPostgres.DataLayer.Info.table(Token)
    Repo.query!("ALTER TABLE #{table} RENAME TO unreachable")

    assert_raise Ash.Error.Unknown, fn -> request(session.token, :get, "/v2/session") end

    Repo.query!("ALTER TABLE unreachable RENAME TO #{table}")
    assert request(session.token, :get, "/v2/session").status == 200
  end

  # As the session transfer worker mints one: the cookie alone, no body or content type.
  defp transfer(token, path \\ "/v2/session/transfer") do
    build_conn()
    |> init_test_session(user_token: token)
    |> post(path)
  end

  defp redeem(transfer_token) do
    build_conn()
    |> init_test_session(%{})
    |> get("/v1/session/transfer/#{transfer_token}")
  end

  # Catches: a transfer token that doesn't sign in on the other side, or signs in twice.
  test "a transfer token signs the session in elsewhere, once" do
    %{"token" => transfer_token} = session!(user!()).token |> transfer() |> json_response(200)

    assert {is_binary(redeem(transfer_token) |> get_session("user_token")),
            redeem(transfer_token) |> get_session("user_token")} == {true, nil}
  end

  # Catches: the worker deployed before `/v2`, which mints at the old path, refused, so
  # everyone moving across signs in again.
  test "a transfer token minted at the old path signs in elsewhere" do
    %{"token" => transfer_token} =
      session!(user!()).token |> transfer("/v1/session/transfer") |> json_response(200)

    assert is_binary(redeem(transfer_token) |> get_session("user_token"))
  end

  # Catches: the minting rate limit lost in the move, or a visitor minting one.
  test "ten transfers in 15 minutes, and only signed in" do
    token = session!(user!()).token
    statuses = for _ <- 1..11, do: transfer(token).status

    assert {statuses, transfer(nil).status} == {List.duplicate(200, 10) ++ [429], 401}
  end

  # Catches: the stored expiry not checked, so a session unused for 45 days lives on.
  test "a session left unused past its expiry no longer signs in" do
    session = session!(user!())
    expire_at!(session, DateTime.add(DateTime.utc_now(), -60))

    assert request(session.token, :get, "/v2/session").status == 404
  end

  # Catches: the expiry never moved, so a user is signed out 45 days after signing in however
  # often they come back.
  test "using a session moves its expiry 45 days on" do
    session = session!(user!())
    expire_at!(session, DateTime.add(DateTime.utc_now(), 2, :day))

    assert request(session.token, :get, "/v2/session").status == 200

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

    sudo = request(session.token, :put, "/v2/session/impersonation", %{user_id: target.id})
    sudo_token = get_session(sudo, "user_token")
    acting = json_response(request(sudo_token, :get, "/v2/session"), 200)

    assert {json_response(sudo, 200)["id"], acting["user_id"], acting["sudoer_id"]} ==
             {target.id, target.id, admin.id}

    assert request(session.token, :get, "/v2/session").status == 404

    back = request(sudo_token, :delete, "/v2/session/impersonation")
    back_token = get_session(back, "user_token")
    returned = json_response(request(back_token, :get, "/v2/session"), 200)

    assert {json_response(back, 200)["id"], returned["user_id"], returned["sudoer_id"]} ==
             {admin.id, admin.id, nil}

    assert request(sudo_token, :get, "/v2/session").status == 404
  end

  # Catches: an admin acting as someone they then ban, stuck as them because the ban refuses
  # everything else, or a banned user using the way back without having acted as anyone.
  test "an admin acting as a banned user returns to themselves, and only they can" do
    admin = user!(tags: [:admin])
    target = user!()
    ban!(target)

    sudo =
      request(session!(admin).token, :put, "/v2/session/impersonation", %{user_id: target.id})

    back = request(get_session(sudo, "user_token"), :delete, "/v2/session/impersonation")

    assert {sudo.status, json_response(back, 200)["id"]} == {200, admin.id}
    assert request(session!(target).token, :delete, "/v2/session/impersonation").status == 403
  end

  # Catches: anyone signed in able to act as someone else, and so read their messages.
  test "only an admin may act as someone else" do
    [user, target] = [user!(), user!()]
    session = session!(user)

    assert request(session.token, :put, "/v2/session/impersonation", %{user_id: target.id}).status ==
             403

    assert request(session.token, :delete, "/v2/session/impersonation").status == 403
  end

  describe "the current session" do
    defp current(token, query \\ "") do
      request(token, :get, "/v2/session" <> query)
    end

    # Catches: a session that can't reach its user, as a token stored without one.
    test "is the request's own, with its user" do
      user = user!()
      session = session!(user)

      body = json_response(current(session.token, "?include=user.profile"), 200)

      assert {body["id"], body["user_id"], body["sudoer_id"], body["user"]["id"],
              is_map(body["user"]["profile"])} ==
               {session.id, user.id, nil, user.id, true}
    end

    # Catches: the session picked by its user rather than by the request, so someone signed
    # in twice sees one of them, or neither.
    test "is the one the request came in, of several" do
      user = user!()
      [first, second] = [session!(user), session!(user)]

      assert {json_response(current(first.token), 200)["id"],
              json_response(current(second.token), 200)["id"]} == {first.id, second.id}
    end

    # Catches: losing who is acting as the user, which the app shows and returns them to.
    test "names the admin acting as its user" do
      [admin, target] = [user!(tags: [:admin]), user!()]
      {:ok, token, _claims} = Flirtual.Accounts.Sessions.start(target.id, sudoer_id: admin.id)

      assert json_response(current(token), 200)["sudoer_id"] == admin.id
    end

    # Catches: a banned user locked out of their own account, and so of why they were banned,
    # or sent it without their profile, which the app reads their link from before it can
    # show the ban (FLIRTUAL-6WZ).
    test "lets a banned user read themselves, with their profile" do
      user = user!() |> ban!()

      body = json_response(current(session!(user).token, "?include=user.profile"), 200)

      assert {body["user"]["id"], is_map(body["user"]["profile"])} == {user.id, true}
    end

    # Catches: someone else's session answered to a request that isn't signed in.
    test "is not found without one" do
      session!(user!())

      assert current(nil).status == 404
    end
  end

  defp request_from(token, region, country, ip \\ "203.0.113.7") do
    build_conn()
    |> Map.put(:remote_ip, {127, 0, 0, 1})
    |> init_test_session(user_token: token)
    |> put_req_header("cf-connecting-ip", ip)
    |> put_req_header("cf-region", region)
    |> put_req_header("cf-ipcountry", country)
    |> get("/v2/session")
  end

  defp trust_cloudflare_headers do
    saved = Application.get_env(:flirtual, FlirtualWeb.ClientIp)
    on_exit(fn -> Application.put_env(:flirtual, FlirtualWeb.ClientIp, saved) end)

    Application.put_env(:flirtual, FlirtualWeb.ClientIp,
      header: "cf-connecting-ip",
      proxies: ["127.0.0.0/8"]
    )
  end

  # Catches: a region listed twice, out of order, or kept forever.
  test "the regions a user is seen in, most recent first" do
    trust_cloudflare_headers()
    user = user!()
    session = session!(user)
    regions = fn -> Flirtual.Accounts.get_actor!(user.id).regions end

    for {region, country} <- [{"Ontario", "CA"}, {"California", "US"}, {"Ontario", "CA"}],
        do: assert(request_from(session.token, region, country).status == 200)

    assert regions.() == ["Ontario, CA", "California, US"]

    for n <- 1..10, do: request_from(session.token, "Region #{n}", "XX")
    assert regions.() == ["Ontario, CA", "California, US"]

    for n <- 1..10, do: request_from(session.token, "Region #{n}", "GB")
    assert length(regions.()) == 10
    assert hd(regions.()) == "Region 10, GB"
  end

  # Catches: a session missing its start time, sign-in method, IP or platform, or them shown to
  # non-moderators.
  test "a session holds when and how it began and where it was last used" do
    trust_cloudflare_headers()
    user = user!()
    session = session!(user)

    {:ok, _} =
      Flirtual.Accounts.record_login(%{
        user_id: user.id,
        session_id: session.id,
        status: :successful,
        method: "discord"
      })

    for ip <- ["203.0.113.7", "203.0.113.8"],
        do: assert(request_from(session.token, "Ontario", "CA", ip).status == 200)

    token = Token |> Ash.Query.filter(jti == ^session.id) |> Ash.read_one!(authorize?: false)

    assert {token.method, token.ip_address, token.platform} ==
             {"discord", "203.0.113.8", "web"}

    assert_in_delta DateTime.diff(DateTime.utc_now(), token.signed_in_at), 0, 5

    last_login = fn viewer ->
      user.id
      |> Flirtual.Accounts.get_user!(
        actor: viewer,
        load: [:last_login_at, :last_login_ip, :last_login_method]
      )
      |> Map.take([:last_login_at, :last_login_ip, :last_login_method])
    end

    assert last_login.(user!(tags: [:moderator])) == %{
             last_login_at: token.signed_in_at,
             last_login_ip: "203.0.113.8",
             last_login_method: "discord"
           }

    assert last_login.(user) |> Map.values() |> Enum.all?(&match?(%Ash.ForbiddenField{}, &1))
  end
end
