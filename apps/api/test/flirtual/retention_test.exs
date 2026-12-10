defmodule Flirtual.RetentionTest do
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Ecto.Changeset
  import Ecto.Query
  import Plug.Test

  alias Flirtual.{Connection, ModerationEvent, Repo, User, Users}
  alias Flirtual.Data.DeleteReason
  alias Flirtual.ObanWorkers.{Daily, PruneAccount, RevokeConnection}
  alias Flirtual.User.{Login, Session}
  alias FlirtualWeb.{SessionController, UsersController}

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)
    Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})

    workers = Application.get_env(:flirtual, Flirtual.ObanWorkers)
    on_exit(fn -> Application.put_env(:flirtual, Flirtual.ObanWorkers, workers) end)

    {:ok, user} = Users.create_from_connection(nil)
    {:ok, user} = user |> change(%{revenuecat_id: nil}) |> Repo.update()
    {:ok, admin} = Users.create_from_connection(nil)

    %{user: Users.get(user.id), admin: admin, workers: workers}
  end

  defp days_from_now(days), do: DateTime.utc_now() |> DateTime.add(days, :day)

  defp run_daily(workers, tasks) do
    Application.put_env(
      :flirtual,
      Flirtual.ObanWorkers,
      Keyword.put(workers, :enabled_cron_tasks, tasks)
    )

    Daily.perform(%Oban.Job{})
  end

  test "retaining sets the date and records it", %{user: user, admin: admin} do
    {:ok, user} = User.retain(user, days_from_now(90), admin)

    assert User.retained?(user)

    assert [%ModerationEvent{moderator_id: moderator_id}] =
             ModerationEvent.list(user.id, type: :account_retained, active: true)

    assert moderator_id == admin.id

    assert PruneAccount.perform(%Oban.Job{args: %{"user_id" => user.id}}) ==
             {:cancel, :retained}
  end

  test "retaining again replaces the date", %{user: user, admin: admin} do
    {:ok, user} = User.retain(user, days_from_now(90), admin)
    until = days_from_now(180)
    {:ok, user} = User.retain(user, until, admin)

    assert user.retained_until == DateTime.truncate(until, :second)
    assert length(ModerationEvent.list(user.id, type: :account_retained, active: true)) == 1
  end

  test "an admin can't delete a retained account", %{user: user, admin: admin} do
    {:ok, user} = User.retain(user, days_from_now(90), admin)
    conn = conn(:delete, "/") |> Plug.Conn.assign(:session, %Session{user: %{admin | tags: [:admin]}})

    assert UsersController.admin_delete(conn, %{"user_id" => user.id}) ==
             {:error, {:conflict, :account_retained}}

    assert Users.get(user.id)
  end

  test "releasing clears the date", %{user: user, admin: admin} do
    {:ok, user} = User.retain(user, days_from_now(90), admin)
    {:ok, user} = User.release_retention(user, admin)

    refute User.retained?(user)
    assert ModerationEvent.list(user.id, type: :account_retained, active: true) == []
  end

  test "a retained user deleting their account is hidden and signed out, not erased",
       %{user: user, admin: admin} do
    {:ok, user} = User.retain(user, days_from_now(90), admin)
    Session.create(user)

    {:ok, _} = Users.delete(Users.get(user.id), %{"reason_id" => hd(DeleteReason.ids())})

    user = Users.get(user.id)
    assert user.deleted_at
    assert user.deactivated_at
    refute User.visible?(user)
    refute Repo.exists?(from(session in Session, where: session.user_id == ^user.id))
  end

  test "a deleted user's email is set aside so they can sign up again", %{admin: admin} do
    {:ok, user} = Users.create_from_connection("retained@flirtual.com")
    {:ok, user} = user |> change(%{revenuecat_id: nil}) |> Repo.update()
    {:ok, user} = User.retain(Users.get(user.id), days_from_now(90), admin)

    {:ok, user} = Users.defer_deletion(user)

    assert user.email == "retained_flirtual.com+#{user.id}@retained.test"
    assert user.previous_email == "retained@flirtual.com"
    assert {:ok, _} = Users.create_from_connection("retained@flirtual.com")
  end

  test "a deleted user's phone number is set aside so they can sign up again", %{user: user} do
    {:ok, user} = user |> change(%{phone_number: "+15555550123"}) |> Repo.update()

    {:ok, user} = Users.defer_deletion(user)

    assert is_nil(user.phone_number)
    assert user.previous_phone_number == "+15555550123"
    assert is_nil(user.listmonk_id)
    assert is_nil(Users.get_by_phone("+15555550123"))
  end

  test "an admin can't impersonate a deleted account", %{user: user, admin: admin} do
    {:ok, user} = Users.defer_deletion(user)
    session = Session.create(%{admin | tags: [:admin]})

    conn =
      conn(:post, "/v1/session/sudo")
      |> Plug.Conn.assign(:session, %{session | user: %{admin | tags: [:admin]}})

    assert SessionController.sudo(conn, %{"user_id" => user.id}) ==
             {:error, {:conflict, :account_deleted}}
  end

  test "a deleted user's connections are revoked but kept", %{user: user} do
    connection =
      Repo.insert!(%Connection{
        user_id: user.id,
        type: :discord,
        uid: "retained",
        display_name: "retained",
        access_token: "access",
        refresh_token: "refresh"
      })

    Oban.Testing.with_testing_mode(:manual, fn ->
      {:ok, _} = Users.defer_deletion(Users.get(user.id))

      assert [%Oban.Job{args: %{"type" => "discord"} = args}] =
               all_enqueued(worker: RevokeConnection)

      refute Map.has_key?(args, "access_token")

      assert %Connection{access_token: "access", refresh_token: "refresh"} =
               RevokeConnection.connection(args)
    end)

    assert %Connection{uid: "retained", access_token: nil, refresh_token: nil} =
             Repo.get(Connection, connection.id)

    assert is_nil(Connection.get(uid: "retained", type: :discord))
  end

  test "a deleted user can't sign in", %{user: user} do
    {:ok, user} = Users.defer_deletion(user)
    conn = conn(:post, "/v1/session") |> init_test_session(%{})

    assert SessionController.create(conn, user, method: :password) ==
             {:error, {:unauthorized, :invalid_credentials}}

    refute Repo.exists?(from(session in Session, where: session.user_id == ^user.id))
    assert Repo.exists?(from(login in Login, where: login.user_id == ^user.id))
  end

  test "a retained ban past 30 days is deferred, then deleted when retention ends",
       %{user: user, admin: admin, workers: workers} do
    {:ok, user} = user |> change(%{banned_at: days_from_now(-31) |> DateTime.truncate(:second)}) |> Repo.update()
    {:ok, user} = User.retain(user, days_from_now(30), admin)

    Oban.Testing.with_testing_mode(:manual, fn ->
      run_daily(workers, [:prune_banned])

      assert Users.get(user.id).deleted_at
      refute_enqueued(worker: PruneAccount, args: %{"user_id" => user.id})

      user
      |> change(%{retained_until: days_from_now(-1) |> DateTime.truncate(:second)})
      |> Repo.update!()

      run_daily(workers, [:prune_banned])

      assert_enqueued(worker: PruneAccount, args: %{"user_id" => user.id})
    end)
  end

  test "a retained user's old logins are kept", %{user: user, admin: admin, workers: workers} do
    {:ok, _} = User.retain(user, days_from_now(90), admin)
    old = days_from_now(-60) |> DateTime.truncate(:second)

    retained = Repo.insert!(%Login{user_id: user.id, created_at: old})
    pruned = Repo.insert!(%Login{user_id: admin.id, created_at: old})

    run_daily(workers, [:prune_sessions])

    assert Repo.get(Login, retained.id)
    refute Repo.get(Login, pruned.id)
  end
end
