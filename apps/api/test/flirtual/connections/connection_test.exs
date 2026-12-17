defmodule Flirtual.Connections.ConnectionTest do
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Ash.Signals.Test
  import Ecto.Query

  require Ash.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Connections, Repo}
  alias Flirtual.Connections.{Connection, Refused, Signals}
  alias Flirtual.Moderation.Event

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})

    %{user: insert_user("user"), other: insert_user("other")}
  end

  describe "refresh" do
    # Bug: a renamed Discord account still shown under its old name and avatar.
    test "stores the name and avatar Discord shows now", %{user: user} do
      {:ok, :linked} =
        Connections.link_connection(:discord, account("d7", avatar: "old"), actor: user)

      previous = Application.get_env(:flirtual, Flirtual.Discord)
      Application.put_env(:flirtual, Flirtual.Discord, Keyword.put(previous || [], :access_token, "bot"))
      on_exit(fn -> Application.put_env(:flirtual, Flirtual.Discord, previous) end)

      Req.Test.stub(Flirtual.Discord, fn conn ->
        Req.Test.json(conn, %{id: "d7", username: "renamed", discriminator: "0", avatar: "new"})
      end)

      :ok = perform_job(Flirtual.ObanWorkers.RefreshConnection, %{"after" => nil})

      assert Map.take(stored(:discord, "d7"), [:display_name, :avatar]) ==
               %{display_name: "renamed", avatar: "new"}
    end

    # Bug: rate-limited batches restarted from their start, so the refresh never finished and
    # each day's batches piled up behind the last.
    test "a rate limit resumes after the last connection refreshed", %{user: user, other: other} do
      {:ok, :linked} = Connections.link_connection(:discord, account("d1"), actor: user)
      {:ok, :linked} = Connections.link_connection(:discord, account("d2"), actor: other)
      [first, second] =
        Enum.sort_by(
          [stored(:discord, "d1"), stored(:discord, "d2")],
          &Flirtual.LegacyShortUUID.decode!(&1.id)
        )

      previous = Application.get_env(:flirtual, Flirtual.Discord)
      Application.put_env(:flirtual, Flirtual.Discord, Keyword.put(previous || [], :access_token, "bot"))
      on_exit(fn -> Application.put_env(:flirtual, Flirtual.Discord, previous) end)

      Req.Test.stub(Flirtual.Discord, fn conn ->
        if String.ends_with?(conn.request_path, "/" <> second.uid) do
          conn |> Plug.Conn.put_resp_header("retry-after", "30") |> Plug.Conn.send_resp(429, "")
        else
          Req.Test.json(conn, %{id: "d1", username: "one", discriminator: "0", avatar: nil})
        end
      end)

      Oban.Testing.with_testing_mode(:manual, fn ->
        :ok = perform_job(Flirtual.ObanWorkers.RefreshConnection, %{"after" => nil})

        assert_enqueued worker: Flirtual.ObanWorkers.RefreshConnection,
                        args: %{"after" => first.id},
                        scheduled_at: {DateTime.add(DateTime.utc_now(), 30), delta: 5}

        assert {:ok, %{conflict?: true}} = Flirtual.ObanWorkers.RefreshConnection.enqueue()
      end)
    end
  end

  describe "link" do
    test "a new account is linked with its tokens encrypted at rest: else they're readable in a dump",
         %{user: user} do
      assert {:ok, :linked} =
               Connections.link_connection(:discord, account("d1", access_token: "secret-a"),
                 actor: user
               )

      assert [raw] =
               Repo.all(
                 from(connection in "connections",
                   where: connection.user_id == type(^Flirtual.LegacyShortUUID.decode!(user.id), Ecto.UUID),
                   select: connection.encrypted_access_token
                 )
               )

      refute raw =~ "secret-a"
      assert %{access_token: "secret-a", user_id: user_id} = stored(:discord, "d1")
      assert user_id == user.id
    end

    test "linking Discord clears the username typed on the profile: else both show" do
      user = insert_user("typed", profile: %{discord: "typed"})
      assert {:ok, :linked} = Connections.link_connection(:discord, account("d9"), actor: user)
      assert Ash.get!(Flirtual.Profiles.Profile, user.id, authorize?: false).discord == nil
    end

    test "linking again keeps a token the provider didn't resend: else re-consent loses the means to revoke",
         %{user: user} do
      {:ok, :linked} =
        Connections.link_connection(:discord, account("d1", access_token: "a", refresh_token: "r"),
          actor: user
        )

      assert {:ok, :already_linked} =
               Connections.link_connection(
                 :discord,
                 account("d1", access_token: "a2", refresh_token: nil),
                 actor: user
               )

      assert %{access_token: "a2", refresh_token: "r"} = stored(:discord, "d1")
    end

    test "a Discord account linked to someone else moves to the actor, who is flagged: else ban evaders keep both accounts",
         %{user: user, other: other} do
      {:ok, :linked} = Connections.link_connection(:discord, account("d1"), actor: other)

      assert {:ok, :linked} = Connections.link_connection(:discord, account("d1"), actor: user)

      assert stored(:discord, "d1").user_id == user.id

      assert [%{details: %{"duplicate_user_ids" => [other_id]}}] =
               Event
               |> Ash.Query.filter(
                 user_id == ^user.id and type == :flagged_duplicate and
                   fragment("?->>'type' = 'connection'", details)
               )
               |> Ash.read!(authorize?: false)

      assert other_id == other.id
    end

    # {type, the previous holder's attributes, the bug the row catches}
    @kept [
      {:google, [], "a Google login moves to whoever re-links it"},
      {:apple, [], "an Apple login moves to whoever re-links it"},
      {:meta, [email: nil], "a user without email loses their only way to log in"}
    ]

    for {type, holder, bug} <- @kept do
      test "#{type} stays with a holder (#{inspect(holder)}): else #{bug}", %{user: user} do
        holder = insert_user("holder", unquote(holder))
        {:ok, :linked} = Connections.link_connection(unquote(type), account("x"), actor: holder)

        assert {:error, %{errors: [%Refused{reason: :connection_in_use}]}} =
                 Connections.link_connection(unquote(type), account("x"), actor: user)

        assert stored(unquote(type), "x").user_id == holder.id
      end
    end

    test "a provider that's turned off links nothing: else FEATURE_CONNECTIONS doesn't gate writes",
         %{user: user} do
      features = Application.fetch_env!(:flirtual, :features)
      Application.put_env(:flirtual, :features, Keyword.put(features, :connections, ["google"]))
      on_exit(fn -> Application.put_env(:flirtual, :features, features) end)

      assert {:error, %{errors: [%Refused{reason: :provider_not_found}]}} =
               Connections.link_connection(:discord, account("d1"), actor: user)

      assert stored(:discord, "d1") == nil
    end
  end

  describe "unlink" do
    test "removes the connection and revokes its grant in a job: else the provider still lists Flirtual",
         %{user: user} do
      {:ok, :linked} =
        Connections.link_connection(:meta, account("m1", access_token: "a"), actor: user)

      connection = stored(:meta, "m1")

      Oban.Testing.with_testing_mode(:manual, fn ->
        assert_emits_signal(
          Signals,
          :connection_removed,
          %{type: :meta, encrypted_access_token: encrypted, encrypted_refresh_token: nil},
          fn -> Connections.unlink_connection!(connection, actor: user) end
        )

        assert encrypted == connection.encrypted_access_token

        assert [%Oban.Job{args: args}] =
                 all_enqueued(worker: AshOban.Signals.Worker, args: %{"listener" => "revoke_grant"})

        assert :ok = perform_job(AshOban.Signals.Worker, args)
      end)

      assert stored(:meta, "m1") == nil
    end

    # {type, the user's email, the error, the bug the row catches}
    @stranding [
      {:meta, nil, :connection_email_required, "a user without email unlinks their only login"},
      {:apple, "x@privaterelay.appleid.com", :connection_email_change_required,
       "a user unlinks the Apple account their Hide My Email address forwards through"}
    ]

    for {type, email, reason, bug} <- @stranding do
      test "#{type} with email #{inspect(email)} stays: else #{bug}" do
        user = insert_user("stranded", email: unquote(email))

        {:ok, :linked} =
          Connections.link_connection(
            unquote(type),
            account("s1", display_name: unquote(email) || "name"),
            actor: user
          )

        assert {:error, %{errors: [%Refused{reason: unquote(reason)}]}} =
                 Connections.unlink_connection(stored(unquote(type), "s1"), actor: user)

        assert stored(unquote(type), "s1")
      end
    end
  end

  defp stored(type, uid) do
    Connection
    |> Ash.Query.for_read(:by_account, %{type: type, uid: uid})
    |> Ash.Query.load([:access_token, :refresh_token])
    |> Ash.read_one!(authorize?: false)
  end

  defp account(uid, fields \\ []) do
    Map.merge(%{uid: uid, display_name: "name-#{uid}"}, Map.new(fields))
  end

  defp insert_user(name, attrs \\ []) do
    Flirtual.Test.Accounts.user!(
      [
        email: "#{name}@connections.test",
        slug: "connections#{name}",
        status: :visible,
        password_hash: "x"
      ] ++ attrs
    )
  end
end
