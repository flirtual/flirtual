defmodule Flirtual.ObanWorkers.DailyTest do
  @moduledoc "What the daily job leaves behind: reminders sent to unused accounts, old sessions gone."
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Accounts.{LegacySession, Login}
  alias Flirtual.ObanWorkers.Daily
  alias Flirtual.Repo
  alias Flirtual.Test.Accounts, as: Fixtures

  setup do
    :ok = Sandbox.checkout(Repo)
    Process.put(:oban_testing, :manual)

    previous = Application.get_env(:flirtual, Flirtual.ObanWorkers)
    on_exit(fn -> Application.put_env(:flirtual, Flirtual.ObanWorkers, previous) end)
    :ok
  end

  defp run(task) do
    Application.put_env(:flirtual, Flirtual.ObanWorkers, enabled_cron_tasks: [task])
    :ok = perform_job(Daily, %{})
  end

  defp days_ago(days),
    do: DateTime.utc_now() |> DateTime.add(-days, :day) |> DateTime.truncate(:second)

  # Bug: the reminder replacing the account's other tags, the wrong reminder for how long it's
  # been unused, or the same one sent again the next day.
  test "an unused account is reminded once, of the deletion it's nearest" do
    user =
      Fixtures.user!(
        exact_active_at: days_ago(705),
        email_confirmed_at: days_ago(800),
        tags: [:verified, :reminder_670]
      )

    run(:prune_inactive)
    run(:prune_inactive)

    assert Fixtures.reload!(user).tags == [:verified, :reminder_700]
    assert [_] = all_enqueued(worker: Flirtual.ObanWorkers.Email)
  end

  # Bug: sessions still able to sign in pruned, which signs people out, or dead ones kept.
  test "only old sessions that can no longer sign in are pruned" do
    user = Fixtures.user!()
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    for {name, expire_at, created_at} <- [
          {"live", DateTime.add(now, 3600), days_ago(10)},
          {"idle", days_ago(1), days_ago(10)},
          {"old", DateTime.add(now, 3600), days_ago(400)}
        ] do
      Ash.Seed.seed!(LegacySession, %{
        id: Ash.UUID.generate(),
        user_id: user.id,
        hashed_token: name,
        expire_at: expire_at,
        created_at: created_at,
        updated_at: created_at
      })
    end

    run(:prune_sessions)

    assert LegacySession |> Ash.read!(authorize?: false) |> Enum.map(& &1.hashed_token) ==
             ["live"]
  end

  # Catches: logins kept past 30 days, or a retained account's logins pruned.
  test "logins over 30 days old are pruned unless the account is retained" do
    user = Fixtures.user!()
    retained = Fixtures.user!(retained_until: DateTime.add(DateTime.utc_now(), 30, :day))

    for {owner, name, created_at} <- [
          {user, "old", days_ago(40)},
          {user, "recent", days_ago(10)},
          {retained, "retained", days_ago(40)}
        ] do
      Ash.Seed.seed!(Login, %{
        user_id: owner.id,
        status: :successful,
        method: name,
        created_at: created_at
      })
    end

    run(:prune_sessions)

    assert Login |> Ash.read!(authorize?: false) |> Enum.map(& &1.method) |> Enum.sort() ==
             ["recent", "retained"]
  end
end
