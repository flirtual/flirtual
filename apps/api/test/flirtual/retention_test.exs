defmodule Flirtual.RetentionTest do
  @moduledoc """
  Accounts an admin keeps until a date: retaining and releasing them, their users deleting
  them, which only hides them, and pruning, which erases them once retention ends. The stores
  answer from a `Req.Test` stub.
  """
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Flirtual.Test.Accounts, only: [ban!: 1, session!: 1, user!: 1]
  import Phoenix.ConnTest
  import Plug.Conn

  require Ash.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Accounts.{Login, User}
  alias Flirtual.Connections.Connection
  alias Flirtual.Moderation.Event
  alias Flirtual.ObanWorkers.{Daily, PruneAccount}
  alias Flirtual.Repo

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})

    workers = Application.get_env(:flirtual, Flirtual.ObanWorkers)
    on_exit(fn -> Application.put_env(:flirtual, Flirtual.ObanWorkers, workers) end)

    test = self()

    Req.Test.stub(Flirtual.Billing, fn conn ->
      send(test, {:store, conn.method, conn.request_path})
      conn |> Plug.Conn.put_status(404) |> Req.Test.json(%{})
    end)

    %{admin: user!(tags: [:admin, :moderator])}
  end

  defp request(user, method, path, body \\ %{}) do
    build_conn()
    |> init_test_session(user_token: session!(user).token)
    |> put_req_header("content-type", "application/json")
    |> dispatch(@endpoint, method, path, Jason.encode!(body))
  end

  defp error(conn), do: json_response(conn, conn.status)["errors"] |> hd() |> Map.get("code")

  defp days_from_now(days),
    do: DateTime.utc_now() |> DateTime.add(days, :day) |> DateTime.truncate(:second)

  defp get(id), do: Ash.get!(User, id, authorize?: false, not_found_error?: false)

  defp retain!(user, admin, until) do
    conn =
      request(admin, :put, "/v2/moderation/standings/#{user.id}/retention", %{until: until})

    assert conn.status == 200
  end

  defp retained_events(user) do
    Event
    |> Ash.Query.filter(user_id == ^user.id and type == :account_retained and is_nil(revoked_at))
    |> Ash.read!(authorize?: false)
  end

  defp run_daily(tasks) do
    Application.put_env(:flirtual, Flirtual.ObanWorkers, enabled_cron_tasks: tasks)
    Oban.Testing.with_testing_mode(:manual, fn -> :ok = perform_job(Daily, %{}) end)
  end

  # Bug: retaining again leaves the first event standing, so the history shows two dates, or
  # releasing leaves the account kept.
  test "retaining moves the date, and releasing ends it", %{admin: admin} do
    user = user!([])

    until = days_from_now(180)
    retain!(user, admin, days_from_now(90))
    retain!(user, admin, until)

    assert {get(user.id).retained_until, Enum.map(retained_events(user), & &1.details)} ==
             {until, [%{"until" => DateTime.to_iso8601(until)}]}

    assert request(admin, :delete, "/v2/moderation/standings/#{user.id}/retention").status == 200
    assert {get(user.id).retained_until, retained_events(user)} == {nil, []}
  end

  # Bug: a moderator keeping an account past its deletion, which only admins decide, or a date
  # already gone accepted.
  test "only an admin retains, and only until a date to come", %{admin: admin} do
    [user, moderator] = [user!([]), user!(tags: [:moderator])]
    path = "/v2/moderation/standings/#{user.id}/retention"

    assert request(moderator, :put, path, %{until: days_from_now(90)}).status == 403
    assert request(admin, :put, path, %{until: days_from_now(-1)}).status == 400

    until = days_from_now(90)
    ban = %{reason_id: "spam", retained_until: until}
    ban_path = "/v2/moderation/standings/#{user.id}/ban"
    assert request(moderator, :put, ban_path, ban).status == 403
    assert get(user.id).retained_until == nil

    assert request(admin, :put, ban_path, ban).status == 200

    assert {get(user.id).retained_until, length(retained_events(user))} == {until, 1}
  end

  # Bug: an admin erasing an account kept for an investigation.
  test "an admin can't delete a retained account", %{admin: admin} do
    user = user!([])
    retain!(user, admin, days_from_now(90))

    conn = request(admin, :delete, "/v2/users/#{user.id}")

    assert {conn.status, error(conn), is_nil(get(user.id))} == {409, "account_retained", false}
  end

  # Bug: the account erased, still showing, still signed in, its email or number unusable for a
  # new account, its connections' grants left live, or its subscriptions left charging.
  test "a retained user deleting their account is hidden and signed out, not erased",
       %{admin: admin} do
    saved = Flirtual.Test.Billing.configure!("chargebee-secret", "revenuecat-secret")
    on_exit(fn -> Flirtual.Test.Billing.restore!(saved) end)

    revenuecat_id = Flirtual.LegacyShortUUID.encode!(Ecto.UUID.generate())

    user =
      user!(
        email: "kept@retention.test",
        phone_number: "+15555550123",
        revenuecat_id: revenuecat_id
      )

    {:ok, :linked} =
      Flirtual.Connections.link_connection(
        :discord,
        %{uid: "kept", display_name: "kept", access_token: "access", refresh_token: "refresh"},
        actor: user
      )

    encrypted = Ash.read_one!(Connection, authorize?: false).encrypted_access_token

    retain!(user, admin, days_from_now(90))
    session = session!(user)

    conn =
      Oban.Testing.with_testing_mode(:manual, fn ->
        build_conn()
        |> init_test_session(user_token: session.token)
        |> put_req_header("content-type", "application/json")
        |> delete("/v2/users/#{user.id}", Jason.encode!(%{reason: "bad_matches"}))
      end)

    assert conn.status == 204
    kept = get(user.id)

    assert {kept.email, kept.previous_email, kept.phone_number, kept.previous_phone_number} ==
             {"kept_retention.test+#{user.id}@retained.test", "kept@retention.test", nil,
              "+15555550123"}

    assert {not is_nil(kept.deleted_at), not is_nil(kept.deactivated_at)} == {true, true}

    assert build_conn()
           |> init_test_session(user_token: session.token)
           |> get("/v2/session")
           |> Map.get(:status) == 404

    assert %Connection{encrypted_access_token: nil, encrypted_refresh_token: nil} =
             Ash.read_one!(Connection, authorize?: false)

    assert {:ok, nil} =
             Connection
             |> Ash.Query.for_read(:by_account, %{type: :discord, uid: "kept"})
             |> Ash.read_one(authorize?: false)

    assert [%{args: %{"payload" => %{"encrypted_access_token" => ^encrypted}}}] =
             all_enqueued(worker: AshOban.Signals.Worker, args: %{"listener" => "revoke_grant"})

    assert_received {:store, "GET", "/v1/subscribers/" <> ^revenuecat_id}
    refute_received {:store, "DELETE", _}
  end

  # Bug: a retained account hidden while its subscriptions keep charging, because the store that
  # would cancel them didn't answer.
  test "a retained user's deletion fails, changing nothing, while a store fails",
       %{admin: admin} do
    saved = Flirtual.Test.Billing.configure!("chargebee-secret", "revenuecat-secret")
    on_exit(fn -> Flirtual.Test.Billing.restore!(saved) end)

    user =
      user!(
        email: "unanswered@retention.test",
        revenuecat_id: Flirtual.LegacyShortUUID.encode!(Ecto.UUID.generate())
      )

    retain!(user, admin, days_from_now(90))
    Req.Test.stub(Flirtual.Billing, &Plug.Conn.send_resp(&1, 500, "{}"))

    conn = request(user, :delete, "/v2/users/#{user.id}", %{reason: "bad_matches"})
    kept = get(user.id)

    assert {conn.status, error(conn), kept.deleted_at, kept.email} ==
             {503, "account_deletion_failed", nil, "unanswered@retention.test"}
  end

  # Bug: a retained account hidden while TalkJS still emails and pushes it messages, or hidden
  # though TalkJS never heard.
  test "a retained user's deletion takes them off TalkJS's emails and pushes, or fails",
       %{admin: admin} do
    config = Application.get_env(:flirtual, Flirtual.Talkjs)
    on_exit(fn -> Application.put_env(:flirtual, Flirtual.Talkjs, config) end)

    Application.put_env(:flirtual, Flirtual.Talkjs,
      app_id: "app",
      access_token: "secret",
      req_options: [plug: {Req.Test, Flirtual.Talkjs}, retry: false]
    )

    user = user!(email: "talkative@retention.test")
    retain!(user, admin, days_from_now(90))
    delete = fn -> request(user, :delete, "/v2/users/#{user.id}", %{reason: "bad_matches"}) end

    Req.Test.stub(Flirtual.Talkjs, &Plug.Conn.send_resp(&1, 500, "{}"))
    conn = Oban.Testing.with_testing_mode(:manual, delete)

    assert {conn.status, error(conn), get(user.id).deleted_at} ==
             {503, "account_deletion_failed", nil}

    test = self()

    Req.Test.stub(Flirtual.Talkjs, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(test, {:talkjs, conn.method, Jason.decode!(body)})
      Req.Test.json(conn, %{})
    end)

    assert Oban.Testing.with_testing_mode(:manual, delete).status == 204
    assert_received {:talkjs, "PUT", %{"email" => [], "pushTokens" => nil}}
  end

  # Bug: one account whose store fails stopping pruning for everyone after it, or pruning an
  # account whose store customer it couldn't delete.
  test "pruning leaves an account whose store fails for the next run", %{admin: admin} do
    saved = Flirtual.Test.Billing.configure!("chargebee-secret", "revenuecat-secret")
    on_exit(fn -> Flirtual.Test.Billing.restore!(saved) end)

    [retained, other] =
      for _ <- 1..2 do
        user = user!(revenuecat_id: Flirtual.LegacyShortUUID.encode!(Ecto.UUID.generate()))
        user = ban!(user)
        user.id |> get() |> Ash.Seed.update!(%{banned_at: days_from_now(-31)})
        user
      end

    retain!(retained, admin, days_from_now(30))
    Req.Test.stub(Flirtual.Billing, &Plug.Conn.send_resp(&1, 500, "{}"))

    run_daily([:prune_banned])

    assert [%{args: %{"user_id" => user_id}}] = all_enqueued(worker: PruneAccount)
    assert {user_id, get(retained.id).deleted_at} == {other.id, nil}

    assert {:error, _} = perform_job(PruneAccount, %{"user_id" => other.id})
    assert get(other.id)
  end

  # Bug: a deleted account signing back in, or an admin seeing the app as one.
  test "a deleted account can't be signed in to, or impersonated", %{admin: admin} do
    user = user!(password: "a long enough password")
    retain!(user, admin, days_from_now(90))

    deletion =
      request(user, :delete, "/v2/users/#{user.id}", %{
        reason: "bad_matches",
        current_password: "a long enough password"
      })

    assert deletion.status == 204

    Req.Test.stub(Flirtual.Turnstile, fn conn -> Req.Test.json(conn, %{"success" => true}) end)

    sign_in =
      build_conn()
      |> put_req_header("content-type", "application/json")
      |> post(
        "/v2/auth/password",
        Jason.encode!(%{
          login: get(user.id).previous_email,
          password: "a long enough password",
          captcha: "human"
        })
      )

    impersonation =
      request(admin, :put, "/v2/session/impersonation", %{user_id: user.id})

    assert {sign_in.status, error(sign_in), impersonation.status, error(impersonation)} ==
             {401, "invalid_credentials", 409, "account_deleted"}
  end

  # Bug: pruning erasing a retained account, or never erasing it once retention ends.
  test "a retained ban past 30 days is hidden, then erased once retention ends",
       %{admin: admin} do
    user = user!([]) |> ban!()
    user.id |> get() |> Ash.Seed.update!(%{banned_at: days_from_now(-31)})
    retain!(user, admin, days_from_now(30))

    run_daily([:prune_banned])
    assert {not is_nil(get(user.id).deleted_at), all_enqueued(worker: PruneAccount)} == {true, []}
    assert perform_job(PruneAccount, %{"user_id" => user.id}) == {:cancel, :retained}

    user.id |> get() |> Ash.Seed.update!(%{retained_until: days_from_now(-1)})
    run_daily([:prune_banned])

    assert [%{args: %{"user_id" => user_id}}] = all_enqueued(worker: PruneAccount)
    assert user_id == user.id
  end

  # Bug: the sign-in history an investigation needs pruned with everyone else's.
  test "a retained user's old logins are kept", %{admin: admin} do
    [retained, other] = [user!([]), user!([])]
    retain!(retained, admin, days_from_now(90))

    for user <- [retained, other],
        do: Ash.Seed.seed!(Login, %{user_id: user.id, created_at: days_from_now(-60)})

    run_daily([:prune_sessions])

    assert Login |> Ash.read!(authorize?: false) |> Enum.map(& &1.user_id) == [retained.id]
  end
end
