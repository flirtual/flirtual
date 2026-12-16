defmodule Flirtual.Moderation.ActionsTest do
  @moduledoc "What moderation actions leave behind: standings, events, reports and appeals."
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Plug.Test

  require Ash.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Moderation, Repo}
  alias Flirtual.Test.Accounts, as: Fixtures
  alias Flirtual.Moderation.{Appeal, Event, Report, Signals, Standing}

  # Announcements run in jobs of their own; these tests check what the actions themselves
  # commit, and the announcement test runs its job by hand.
  setup do
    :ok = Sandbox.checkout(Repo)
    Process.put(:oban_testing, :manual)

    users =
      Map.new([:user, :other, :third, :moderator, :admin], fn name ->
        tags =
          case name do
            :moderator -> [:moderator]
            :admin -> [:moderator, :admin]
            _ -> []
          end

        n = System.unique_integer([:positive])

        user =
          Fixtures.user!(
            email: "a#{n}@moderation.test",
            slug: "actions#{n}",
            tags: tags,
            profile: %{display_name: "User #{n}"}
          )

        {name, user}
      end)

    %{users: users}
  end

  defp standing(user), do: Ash.get!(Standing, user.id, authorize?: false)

  defp events(user) do
    Event
    |> Ash.Query.filter(user_id == ^user.id)
    |> Ash.Query.sort(created_at: :asc)
    |> Ash.read!(authorize?: false)
  end

  # Tags written back from the copy each admin loaded, so the second save drops the first's.
  test "tags added and removed from stale copies all stick", %{users: users} do
    stale = standing(users.other)
    tag = &Ash.update!(stale, %{tag: &2}, action: &1, actor: users.admin)

    tag.(:add_tag, :beta_tester)
    tag.(:add_tag, :debugger)
    assert standing(users.other).tags == [:beta_tester, :debugger]

    tag.(:remove_tag, :beta_tester)
    assert standing(users.other).tags == [:debugger]
  end

  # A search that leaves out an optional filter (status, here) crashing on the missing argument.
  test "a search names only the filters it uses", %{users: users} do
    assert {:ok, %{ids: [id], has_more: false}} =
             Standing
             |> Ash.ActionInput.for_action(:search, %{search: users.other.profile.slug},
               actor: users.moderator
             )
             |> Ash.run_action()

    assert id == users.other.id
  end

  test "a ban settles the status, records who banned for what, and silences open reports",
       %{users: users} do
    report =
      Ash.create!(Report, %{target_id: users.other.id, reason_id: "spam"}, actor: users.user)

    {:ok, banned} =
      Moderation.ban_user(standing(users.other), "spam", %{message: "Spamming everyone"},
        actor: users.moderator
      )

    [ban] = events(users.other) |> Enum.filter(&(&1.type == :banned))

    # A ban that forgot the status, the moderator, or the reports against the user.
    assert {banned.moderation_status, ban.moderator_id, ban.reason_id, ban.message,
            Ash.get!(Report, report.id, authorize?: false).status} ==
             {:banned, users.moderator.id, "spam", "Spamming everyone", :reviewed}
  end

  test "a ban's announcement emails the user, after the ban commits", %{users: users} do
    {:ok, _} =
      Moderation.ban_user(standing(users.other), "spam", %{message: "Spamming everyone"},
        actor: users.moderator
      )

    # An email sent from inside the ban's transaction, before anything announced it.
    refute_enqueued(worker: Flirtual.ObanWorkers.Email)

    [job] =
      all_enqueued(worker: AshOban.Signals.Worker, args: %{"listener" => "announce_standing"})

    assert :ok = perform_job(AshOban.Signals.Worker, job.args)

    assert [%{args: %{"kind" => "suspended", "user_id" => user_id}}] =
             all_enqueued(worker: Flirtual.ObanWorkers.Email)

    assert user_id == users.other.id
  end

  test "an unban revokes the ban and grants the appeal against it", %{users: users} do
    {:ok, _} = Moderation.ban_user(standing(users.other), "spam", actor: users.moderator)

    {:ok, appeal} =
      Moderation.appeal_ban(String.duplicate("please ", 4), actor: Fixtures.reload!(users.other))

    {:ok, unbanned} = Moderation.unban_user(standing(users.other), actor: users.admin)

    [ban] = events(users.other) |> Enum.filter(&(&1.type == :banned))

    # An unban that left the ban standing (still active) or the appeal pending.
    assert {unbanned.moderation_status, unbanned.banned_at, ban.revoked_at != nil,
            Ash.get!(Appeal, appeal.id, authorize?: false).status} ==
             {:active, nil, true, :granted}
  end

  test "a ban can't be lifted from someone who isn't banned", %{users: users} do
    assert {:error, %Ash.Error.Invalid{errors: [%AshStateMachine.Errors.NoMatchingTransition{}]}} =
             Moderation.unban_user(standing(users.other), actor: users.admin)
  end

  test "a banned user appeals a ban once", %{users: users} do
    {:ok, _} = Moderation.ban_user(standing(users.other), "spam", actor: users.moderator)
    banned = Fixtures.reload!(users.other)
    {:ok, _} = Moderation.appeal_ban(String.duplicate("please ", 4), actor: banned)

    assert {:error, %Ash.Error.Invalid{errors: [%Moderation.Errors.AlreadyAppealed{}]}} =
             Moderation.appeal_ban(String.duplicate("again ", 4), actor: banned)
  end

  # Bans from before moderation events have no `banned` event to tie an appeal to.
  test "a ban without an event is appealed once too", %{users: users} do
    banned = Fixtures.ban!(users.other)
    {:ok, _} = Moderation.appeal_ban(String.duplicate("please ", 4), actor: banned)

    assert {:error, %Ash.Error.Invalid{errors: [%Moderation.Errors.AlreadyAppealed{}]}} =
             Moderation.appeal_ban(String.duplicate("again ", 4), actor: banned)
  end

  test "a warning that shadowbans hides the user until they acknowledge it", %{users: users} do
    {:ok, warned} =
      Moderation.warn_user(standing(users.other), "spam", "Please stop that", %{shadowban: true},
        actor: users.moderator
      )

    {:ok, acknowledged} =
      Moderation.acknowledge_warning(warned, actor: Fixtures.reload!(users.other))

    [warning] = events(users.other) |> Enum.filter(&(&1.type == :warned))

    # An acknowledgement that left the warning's shadowban, or the warning unacknowledged.
    assert {warned.moderation_status, standing(users.other).moderation_status,
            acknowledged.moderator_message, warning.acknowledged_at != nil} ==
             {:shadowbanned, :active, nil, true}
  end

  test "a second reporter hides the target until reviews leave fewer than two open",
       %{users: users} do
    first =
      Ash.create!(Report, %{target_id: users.other.id, reason_id: "spam"}, actor: users.user)

    after_one = standing(users.other).moderation_status
    Ash.create!(Report, %{target_id: users.other.id, reason_id: "spam"}, actor: users.third)
    after_two = standing(users.other).moderation_status
    {:ok, _} = Moderation.review_report(first, actor: users.moderator)

    # Shadowbanning on the first report, or never lifting it once reviewed.
    assert {after_one, after_two, standing(users.other).moderation_status} ==
             {:active, :shadowbanned, :active}
  end

  # Bug: the reporter still shown the person they reported.
  test "a report blocks who it reports, for the reporter", %{users: users} do
    Ash.create!(Report, %{target_id: users.other.id, reason_id: "spam"}, actor: users.user)

    assert Flirtual.Matchmaking.Block
           |> Ash.Query.filter(profile_id == ^users.user.id)
           |> Ash.read!(authorize?: false)
           |> Enum.map(& &1.target_id) == [users.other.id]
  end

  # Bug: a report with no target saved, then crashed blocking nobody.
  test "a report names who it reports", %{users: users} do
    assert {:error, %Ash.Error.Invalid{errors: [%{field: :target_id}]}} =
             Ash.create(Report, %{reason_id: "spam"}, actor: users.user)
  end

  test "a passed age check lifts an underage ban made before it, and clears the birthday",
       %{users: users} do
    {:ok, _} =
      Moderation.ban_underage(standing(users.user), %{source: "date_of_birth"}, actor: users.user)

    check =
      Ash.Seed.seed!(Moderation.AgeVerification, %{
        user_id: users.user.id,
        provider: :yoti,
        status: :complete,
        method: "doc_scan",
        created_at: DateTime.utc_now() |> DateTime.add(1, :second) |> DateTime.truncate(:second)
      })

    :ok =
      Ash.Signals.Test.react_to_signal(Signals, :age_verification_passed, %{
        age_verification_id: check.id,
        user_id: users.user.id
      })

    [unban] = events(users.user) |> Enum.filter(&(&1.type == :unbanned))

    # Ignoring the check, or lifting the ban without saying which check lifted it.
    assert {standing(users.user).moderation_status, Fixtures.reload!(users.user).born_at,
            unban.details} ==
             {:active, nil,
              %{
                "source" => "age_verification",
                "age_verification_id" => check.id,
                "method" => "doc_scan"
              }}
  end

  test "a passed age check doesn't lift a ban for anything but age", %{users: users} do
    {:ok, _} = Moderation.ban_user(standing(users.other), "spam", actor: users.moderator)

    check =
      Ash.Seed.seed!(Moderation.AgeVerification, %{
        user_id: users.other.id,
        provider: :yoti,
        status: :complete,
        created_at: DateTime.utc_now() |> DateTime.add(1, :second) |> DateTime.truncate(:second)
      })

    :ok =
      Ash.Signals.Test.react_to_signal(Signals, :age_verification_passed, %{
        age_verification_id: check.id,
        user_id: users.other.id
      })

    assert standing(users.other).moderation_status == :banned
  end

  test "an under-18 age range from Apple is kept in our words and bans the user",
       %{users: users} do
    Moderation.AgeVerification
    |> Ash.Changeset.for_create(
      :record_age_range,
      %{
        user_id: users.user.id,
        provider: :apple,
        declaration: "GUARDIAN_DECLARED",
        age_lower: 13,
        age_upper: 15
      },
      actor: users.user,
      context: %{region: "CA"}
    )
    |> Ash.create!()

    [range] = Ash.read!(Moderation.AgeVerification, authorize?: false)
    [ban] = events(users.user) |> Enum.filter(&(&1.type == :banned))

    # Storing Apple's own declaration, or not banning on an upper bound under 18.
    assert {range.declaration, range.region, standing(users.user).moderation_status,
            ban.reason_id, ban.details["age_range"]["declaration"]} ==
             {"guardian_declared", "CA", :banned, "underage", "guardian_declared"}
  end

  test "a flagged image reaches moderators with whose profile it is on", %{users: users} do
    image =
      Ash.Seed.seed!(Flirtual.Media.Image, %{
        id: Ash.UUID.generate(),
        original_file: "moderation-test-#{System.unique_integer([:positive])}",
        profile_id: users.other.id,
        created_at: DateTime.utc_now() |> DateTime.truncate(:second),
        updated_at: DateTime.utc_now() |> DateTime.truncate(:second)
      })

    Ash.Seed.seed!(Event, %{
      type: :flagged_image,
      user_id: users.other.id,
      details: %{"image_id" => image.id}
    })

    conn =
      conn(:get, "/moderation/events?types=flagged_image")
      |> Ash.PlugHelpers.set_actor(users.moderator)
      |> FlirtualWeb.RestRouter.call([])

    %{"results" => [%{"images" => images}]} = Jason.decode!(conn.resp_body)

    # Sending the image without its owner, as the queue's image toolbar needs it.
    assert Enum.map(images, &{&1["image"]["id"], &1["user_id"]}) == [{image.id, users.other.id}]
  end

  # Catches: a list that only overlaps or contains the flag's counted as the same flag, a flag
  # of another type counted, or a flag silenced for good after the user acknowledged a warning.
  test "a flag repeats while an identical one stands since the last acknowledgement",
       %{users: %{other: user}} do
    seed = fn type, details, created_at ->
      Ash.Seed.seed!(Event, %{
        type: type,
        user_id: user.id,
        details: details,
        created_at: created_at
      })
    end

    seed.(:flagged_keyword, %{"flags" => ["a", "b"], "context" => []}, ~U[2026-01-01 00:00:00Z])

    for {type, identity, repeated} <- [
          {:flagged_keyword, %{flags: ["b", "a"]}, true},
          {:flagged_keyword, %{}, true},
          {:flagged_keyword, %{flags: ["a"]}, false},
          {:flagged_keyword, %{flags: ["a", "b", "c"]}, false},
          {:flagged_domain, %{}, false}
        ] do
      assert Moderation.flag_repeated!(user.id, type, identity) == repeated,
             "#{type} #{inspect(identity)}"
    end

    seed.(:warn_acknowledged, %{}, ~U[2026-02-01 00:00:00Z])

    refute Moderation.flag_repeated!(user.id, :flagged_keyword, %{flags: ["a", "b"]})
  end

  describe "Yoti's signature" do
    setup do
      key = :public_key.generate_key({:rsa, 2048, 65_537})
      {:RSAPrivateKey, _, modulus, exponent, _, _, _, _, _, _, _} = key

      public =
        :public_key.pem_encode([
          :public_key.pem_entry_encode(:SubjectPublicKeyInfo, {:RSAPublicKey, modulus, exponent})
        ])

      %{key: key, public: public}
    end

    defp sign(payload, key) do
      :public_key.sign(payload, :sha256, key,
        rsa_padding: :rsa_pkcs1_pss_padding,
        rsa_pss_saltlen: 256 - 32 - 2,
        rsa_mgf1_md: :sha256
      )
      |> Base.encode64()
    end

    test "accepts the body Yoti signed and refuses a changed one", %{key: key, public: public} do
      signature = sign(~s({"session_key":"abc","topic":"session_completion"}), key)

      body =
        ~s({"session_key": "abc", "topic": "session_completion", "signature": "#{signature}", "sequence_number": 4})

      changed = String.replace(body, "abc", "abd")
      provider = Moderation.AgeVerification.YotiProvider

      assert {provider.verify_signature(body, %{}, public),
              provider.verify_signature(changed, %{}, public)} ==
               {:ok, {:error, :invalid_signature}}
    end
  end
end
