defmodule Flirtual.Accounts.ThirdPartySyncTest do
  @moduledoc "Keeping TalkJS's copy of a user current, as AshOban runs the listener; TalkJS is a stub."
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Flirtual.Test.Accounts, only: [user!: 0, user!: 1]

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Accounts, LegacyShortUUID, Repo, Talkjs}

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

  describe "push tokens" do
    # TalkJS as a stub holding `talkjs_user` (nil: not there), telling the test each write.
    defp stub_talkjs(talkjs_user) do
      test = self()

      Req.Test.stub(Talkjs, fn conn ->
        case conn.method do
          "GET" when is_nil(talkjs_user) ->
            Req.Test.json(%{conn | status: 404}, %{"errorCode" => "USER_NOT_FOUND"})

          "GET" ->
            Req.Test.json(conn, talkjs_user)

          "PUT" ->
            {:ok, body, conn} = Plug.Conn.read_body(conn)
            send(test, {:talkjs_put, conn.request_path, Jason.decode!(body)})
            Req.Test.json(conn, %{})
        end
      end)
    end

    # Runs the device token change and then its TalkJS sync job, as Oban would.
    defp change_token(user, action) do
      Oban.Testing.with_testing_mode(:manual, fn ->
        user
        |> Ash.Changeset.for_update(action, %{type: :apns, token: "device"}, authorize?: false)
        |> Ash.update!()

        Oban.drain_queue(queue: :default, with_safety: false)
      end)
    end

    defp tokens_put(user) do
      path = "/v1/app/users/#{LegacyShortUUID.decode!(user.id)}"
      for {:talkjs_put, ^path, %{"pushTokens" => tokens}} <- drain(), do: tokens
    end

    defp drain do
      receive do
        message -> [message | drain()]
      after
        0 -> []
      end
    end

    # Catches: the sync job refused for want of an actor, or crashing on a TalkJS user
    # holding no tokens yet (`pushTokens: null`).
    test "registering a device gives TalkJS its token" do
      user = user!()
      stub_talkjs(%{"id" => LegacyShortUUID.decode!(user.id), "pushTokens" => nil})

      assert %{success: 1, failure: 0} = change_token(user, :add_push_token)
      assert tokens_put(user) == [%{"apns:device" => true}]
    end

    # Catches: a token registered before TalkJS has the user, as just after signing up, never
    # reaching it.
    test "registering a device creates the TalkJS user it doesn't have yet" do
      user = user!()
      stub_talkjs(nil)

      assert %{success: 1, failure: 0} = change_token(user, :add_push_token)

      path = "/v1/app/users/#{LegacyShortUUID.decode!(user.id)}"

      assert [{:talkjs_put, ^path, %{"role" => "user"} = created} | rest] = drain()
      refute Map.has_key?(created, "pushTokens")
      assert [{:talkjs_put, ^path, %{"pushTokens" => %{"apns:device" => true}}}] = rest
    end

    # Catches: a token the push service dropped still held by TalkJS, which keeps sending to it.
    test "removing a device takes its token back from TalkJS" do
      user = user!(apns_tokens: ["device"])

      stub_talkjs(%{
        "id" => LegacyShortUUID.decode!(user.id),
        "pushTokens" => %{"apns:device" => true}
      })

      assert %{success: 1, failure: 0} = change_token(user, :remove_push_token)
      assert tokens_put(user) == [%{"apns:device" => nil}]
    end
  end
end
