defmodule Flirtual.Accounts.ThirdPartySyncTest do
  @moduledoc "Keeping TalkJS's copy of a user current, as AshOban runs the listener; TalkJS is a stub."
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Flirtual.Test.Accounts, only: [user!: 0]

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Accounts, Repo, Talkjs}

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})

    config = Application.get_env(:flirtual, Talkjs)
    on_exit(fn -> Application.put_env(:flirtual, Talkjs, config) end)

    Application.put_env(:flirtual, Talkjs,
      app_id: "app",
      access_token: "secret",
      req_options: [plug: {Req.Test, Talkjs}, retry: false]
    )

    :ok
  end

  defp sync_talkjs_jobs(user) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      Accounts.user_changed!(user.id, authorize?: false)

      for %Oban.Job{args: args} <-
            all_enqueued(worker: AshOban.Signals.Worker, args: %{"listener" => "sync_talkjs"}),
          do: perform_job(AshOban.Signals.Worker, args)
    end)
  end

  # Catches: a failed sync answered as done, so the job is never retried and TalkJS keeps the
  # user as they were.
  test "a sync TalkJS refuses fails its job, so it is retried" do
    user = user!()
    Req.Test.stub(Talkjs, &Plug.Conn.send_resp(&1, 500, "{}"))

    assert [{:error, _}] = sync_talkjs_jobs(user)
  end

  # Catches: the listener failing even when TalkJS took the update.
  test "a sync TalkJS takes is done" do
    user = user!()
    Req.Test.stub(Talkjs, &Req.Test.json(&1, %{}))

    assert sync_talkjs_jobs(user) == [:ok]
  end
end
