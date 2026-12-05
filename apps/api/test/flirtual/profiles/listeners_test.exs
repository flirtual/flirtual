defmodule Flirtual.Profiles.ListenersTest do
  @moduledoc "What a profile change sets off once its signals' listeners run, as AshOban runs them."
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Flirtual.Test.Profiles

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Matchmaking.Queue
  alias Flirtual.Profiles
  alias Flirtual.Profiles.ProfilePreferences
  alias Flirtual.Repo

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    user = insert_user("listeners#{System.unique_integer([:positive])}")
    %{user: user, profile: Profiles.get_profile!(user.id, actor: user)}
  end

  defp listeners do
    for %Oban.Job{args: %{"listener" => listener}} <- all_enqueued(worker: AshOban.Signals.Worker),
        uniq: true,
        do: listener
  end

  defp perform_listener(listener) do
    for %Oban.Job{args: args} <-
          all_enqueued(worker: AshOban.Signals.Worker, args: %{"listener" => listener}),
        do: assert(:ok = perform_job(AshOban.Signals.Worker, args))
  end

  defp compute_jobs(user_id) do
    for %Oban.Job{args: %{"primary_key" => %{"profile_id" => ^user_id, "kind" => kind}}} <-
          all_enqueued(worker: Queue.AshOban.Worker.Compute),
        uniq: true,
        do: kind
  end

  # Catches: changed preferences no longer reaching matchmaking, so a queue keeps serving people
  # outside the new filters and never records when they changed.
  test "new preferences prune and recompute the queues", %{user: user} do
    Oban.Testing.with_testing_mode(:manual, fn ->
      ProfilePreferences
      |> Ash.get!(user.id, authorize?: false)
      |> Profiles.update_preferences!(%{agemin: 20, agemax: 30}, actor: user)

      perform_listener("refresh")

      assert Enum.sort(compute_jobs(user.id)) == ["friend", "love"]
    end)

    for kind <- [:love, :friend] do
      queue = Ash.get!(Queue, %{profile_id: user.id, kind: kind}, authorize?: false)
      assert queue.filters_updated_at, "#{kind} queue has no filters_updated_at"
    end
  end

  # Catches: a profile edit no longer recomputing the queues, or no longer reaching the copies of
  # the user that Listmonk and TalkJS keep.
  test "a profile edit recomputes the queues and syncs third parties",
       %{user: user, profile: profile} do
    Oban.Testing.with_testing_mode(:manual, fn ->
      Profiles.update_profile!(profile, %{display_name: "Ada"}, actor: user)

      assert MapSet.subset?(
               MapSet.new(["recompute", "sync_listmonk", "sync_talkjs"]),
               MapSet.new(listeners())
             )

      perform_listener("recompute")

      assert Enum.sort(compute_jobs(user.id)) == ["friend", "love"]
    end)
  end

  # Catches: someone coming back calling Listmonk and TalkJS every hour they're active, when
  # only search reads their last-active time.
  test "coming back reindexes for search and nothing else", %{user: user} do
    session = user |> Flirtual.Test.Accounts.session!() |> Repo.preload(:user)

    Oban.Testing.with_testing_mode(:manual, fn ->
      Flirtual.User.Session.maybe_update_activity(session)
      assert listeners() == ["sync_activity"]
    end)
  end
end
