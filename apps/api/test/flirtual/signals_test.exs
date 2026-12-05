defmodule Flirtual.SignalsTest do
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Ash.Signals.Test

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Repo, User, Users}
  alias Flirtual.Test.SignalReaction

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})

    [actor, changed] =
      for name <- ["actor", "changed"],
          do: Repo.insert!(%User{email: "#{name}@signals.test", slug: "signals#{name}"})

    %{actor: Users.get(actor.id), changed: changed}
  end

  test "a listener delivered by AshOban runs in a job, as the emitting actor",
       %{actor: actor, changed: changed} do
    Oban.Testing.with_testing_mode(:manual, fn ->
      :ok =
        react_to_signal(Flirtual.Accounts.Signals, :user_changed, %{user_id: changed.id},
          actor: actor
        )

      assert Ash.read!(SignalReaction, authorize?: false) == []

      assert [%Oban.Job{args: args}] =
               all_enqueued(worker: AshOban.Signals.Worker, args: %{"listener" => "record"})

      assert :ok = perform_job(AshOban.Signals.Worker, args)
    end)

    assert [%SignalReaction{user_id: user_id, actor_id: actor_id}] =
             Ash.read!(SignalReaction, authorize?: false)

    assert {user_id, actor_id} == {changed.id, actor.id}
  end
end
