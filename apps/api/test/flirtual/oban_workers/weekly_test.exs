defmodule Flirtual.ObanWorkers.WeeklyTest do
  @moduledoc "Who the weekly job sends a digest of the likes waiting on them."
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Accounts.EmailNotifications
  alias Flirtual.Matchmaking.LikesAndPasses
  alias Flirtual.ObanWorkers.{LikeDigest, Weekly}
  alias Flirtual.Repo
  alias Flirtual.Test.Accounts, as: Fixtures

  setup do
    :ok = Sandbox.checkout(Repo)
    Process.put(:oban_testing, :manual)

    previous = Application.get_env(:flirtual, Flirtual.ObanWorkers)
    Application.put_env(:flirtual, Flirtual.ObanWorkers, enabled_cron_tasks: [:like_digest])
    on_exit(fn -> Application.put_env(:flirtual, Flirtual.ObanWorkers, previous) end)
    :ok
  end

  defp user!(name) do
    Fixtures.user!(
      slug: "weekly#{name}",
      status: :visible,
      email_confirmed_at: DateTime.utc_now() |> DateTime.truncate(:second)
    )
  end

  defp respond!(from, to, type, days_ago \\ 1) do
    Ash.Seed.seed!(LikesAndPasses, %{
      profile_id: from.id,
      target_id: to.id,
      type: type,
      kind: :love,
      created_at: DateTime.utc_now() |> DateTime.add(-days_ago, :day) |> DateTime.truncate(:second)
    })
  end

  # Bug: a digest for someone who already answered, whose likes are older than the week, or who
  # turned like emails off; or none for someone with a like waiting.
  test "goes to whoever has a like from this week waiting, and wants to hear of it" do
    liker = user!("liker")
    [waiting, answered, stale, muted] = Enum.map(~w(waiting answered stale muted), &user!/1)

    for target <- [waiting, answered, muted], do: respond!(liker, target, :like)
    respond!(liker, stale, :like, 9)
    respond!(answered, liker, :pass)

    muted.id
    |> then(&Ash.get!(EmailNotifications, &1, authorize?: false))
    |> Ash.Seed.update!(%{likes: false})

    :ok = perform_job(Weekly, %{})

    assert Enum.map(all_enqueued(worker: LikeDigest), & &1.args["user_id"]) == [waiting.id]
  end
end
