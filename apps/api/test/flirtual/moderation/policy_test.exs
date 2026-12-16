defmodule Flirtual.Moderation.PolicyTest do
  @moduledoc """
  Who may do what in moderation, viewer by target: moderators moderate, admins also lift bans,
  run payments bans and tag accounts, nobody moderates themselves, review accounts can't be banned, and nobody
  sees or reviews a report against themselves.
  """
  use ExUnit.Case, async: false

  require Ash.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Repo
  alias Flirtual.Test.Accounts, as: Fixtures
  alias Flirtual.Moderation.{AgeVerification, Appeal, Event, Flag, Report, Standing}

  setup do
    :ok = Sandbox.checkout(Repo)

    users = %{
      user: insert(%{tags: []}),
      other: insert(%{tags: []}),
      moderator: insert(%{tags: [:moderator]}),
      admin: insert(%{tags: [:moderator, :admin]}),
      review: insert(%{tags: [:review]}),
      banned: insert(%{tags: []}) |> Fixtures.ban!()
    }

    actors = Map.new(users, fn {name, user} -> {name, Fixtures.reload!(user)} end)
    %{actors: actors, users: users}
  end

  defp insert(fields) do
    n = System.unique_integer([:positive])

    Fixtures.user!(
      [
        email: "u#{n}@moderation.test",
        slug: "moderation#{n}",
        profile: %{display_name: "User #{n}"}
      ] ++ Map.to_list(fields)
    )
  end

  defp standing(user), do: Ash.get!(Standing, user.id, authorize?: false)

  defp can?(actor, subject), do: Ash.can?(subject, actor, maybe_is: false)

  describe "standings" do
    @standing_cases [
      # A plain user banning someone: the old policy let only moderators ban.
      {:ban, %{reason_id: "spam"}, :user, :other, false},
      {:ban, %{reason_id: "spam"}, :moderator, :other, true},
      {:ban, %{reason_id: "spam"}, :admin, :other, true},
      # A moderator banning themselves, which the controller refused.
      {:ban, %{reason_id: "spam"}, :moderator, :moderator, false},
      # Review accounts (app store reviewers) could never be banned.
      {:ban, %{reason_id: "spam"}, :admin, :review, false},
      # Unbanning was admin-only.
      {:unban, %{}, :moderator, :banned, false},
      {:unban, %{}, :admin, :banned, true},
      {:shadowban, %{}, :user, :other, false},
      {:shadowban, %{}, :moderator, :other, true},
      {:unshadowban, %{}, :user, :other, false},
      {:unshadowban, %{}, :moderator, :other, true},
      {:warn, %{reason_id: "spam", message: "Please stop"}, :user, :other, false},
      {:warn, %{reason_id: "spam", message: "Please stop"}, :moderator, :other, true},
      # A moderator warning themselves, which the controller refused.
      {:warn, %{reason_id: "spam", message: "Please stop"}, :moderator, :moderator, false},
      {:revoke_warning, %{}, :user, :other, false},
      {:revoke_warning, %{}, :moderator, :other, true},
      # Only the warned user acknowledges their warning, not a moderator on their behalf.
      {:acknowledge_warning, %{}, :user, :user, true},
      {:acknowledge_warning, %{}, :moderator, :user, false},
      # Payments bans were admin-only.
      {:ban_payments, %{}, :moderator, :other, false},
      {:ban_payments, %{}, :admin, :other, true},
      {:unban_payments, %{}, :moderator, :other, false},
      {:unban_payments, %{}, :admin, :other, true},
      {:update_note, %{moderator_note: "note"}, :user, :other, false},
      {:update_note, %{moderator_note: "note"}, :moderator, :other, true},
      # Tags (including moderator and admin) were admin-only.
      {:add_tag, %{tag: :verified}, :moderator, :other, false},
      {:add_tag, %{tag: :verified}, :admin, :other, true},
      {:remove_tag, %{tag: :verified}, :moderator, :other, false},
      {:remove_tag, %{tag: :verified}, :admin, :other, true},
      # An underage ban comes from the user's own birthday or age range, never another's.
      {:ban_underage, %{source: %{}}, :user, :user, true},
      {:ban_underage, %{source: %{}}, :moderator, :other, false},
      # Only moderation itself lifts an underage ban or a reports' shadowban.
      {:unban_age_verified, %{age_verification_id: Ash.UUID.generate()}, :admin, :banned, false},
      {:auto_shadowban, %{}, :admin, :other, false},
      {:lift_auto_shadowban, %{}, :admin, :other, false}
    ]

    for {action, input, viewer, target, expected} <- @standing_cases do
      test "#{viewer} #{action} #{target}: #{expected}", %{actors: actors, users: users} do
        assert can?(
                 actors[unquote(viewer)],
                 {standing(users[unquote(target)]), unquote(action), unquote(Macro.escape(input))}
               ) == unquote(expected)
      end
    end

    test "a user reads their own standing and a moderator anyone's, but not other users",
         %{actors: actors, users: users} do
      read = fn viewer, target ->
        Standing
        |> Ash.Query.for_read(:read, %{}, actor: actors[viewer])
        |> Ash.Query.filter(id == ^users[target].id)
        |> Ash.read!()
        |> length()
      end

      assert {read.(:user, :user), read.(:user, :other), read.(:moderator, :other)} == {1, 0, 1}
    end

    test "a user sees their warning but not the moderators' note about them",
         %{actors: actors, users: users} do
      Ash.Seed.update!(users.user, %{moderator_note: "watch"})
      own = Ash.get!(Standing, users.user.id, actor: actors.user)
      seen = Ash.get!(Standing, users.user.id, actor: actors.moderator)

      assert {match?(%Ash.ForbiddenField{}, own.moderator_note), seen.moderator_note} ==
               {true, "watch"}
    end

    test "only moderators search users", %{actors: actors} do
      assert {can?(actors.user, {Standing, :search, %{}}),
              can?(actors.moderator, {Standing, :search, %{}})} == {false, true}
    end
  end

  describe "moderation events" do
    setup %{users: users} do
      events =
        for {type, name} <- [warned: :warned, payments_banned: :admin_only, exit_survey: :survey],
            into: %{} do
          {:ok, event} =
            Ash.create(Event, %{type: type, user_id: users.other.id},
              action: :record,
              authorize?: false
            )

          {name, event}
        end

      %{events: events}
    end

    test "moderators read the log and the queue, users don't", %{actors: actors, events: events} do
      for {action, options} <- [read: [], queue: [page: [limit: 100]]] do
        ids = fn viewer ->
          Event
          |> Ash.Query.for_read(action, %{}, actor: actors[viewer])
          |> Ash.read!(options)
          |> then(&if(is_list(&1), do: &1, else: &1.results))
          |> MapSet.new(& &1.id)
        end

        # Payments bans, deletions and appeals are for admins only.
        assert {action, ids.(:user), ids.(:moderator), ids.(:admin)} ==
                 {action, MapSet.new(), MapSet.new([events.warned.id]),
                  MapSet.new([events.warned.id, events.admin_only.id, events.survey.id])}
      end
    end

    test "an exit survey never says whose it is", %{actors: actors, events: events} do
      survey = Ash.get!(Event, events.survey.id, actor: actors.admin)
      assert match?(%Ash.ForbiddenField{}, survey.user_id)
    end

    test "moderators review events, users can't, and nobody records them by hand",
         %{actors: actors, events: events} do
      assert {can?(actors.user, {events.warned, :review}),
              can?(actors.moderator, {events.warned, :review}),
              can?(actors.admin, {Event, :record, %{type: :warned}})} == {false, true, false}
    end
  end

  describe "reports" do
    setup %{actors: actors, users: users} do
      against_moderator =
        Ash.create!(Report, %{target_id: users.moderator.id, reason_id: "spam"},
          actor: actors.user
        )

      against_other =
        Ash.create!(Report, %{target_id: users.other.id, reason_id: "spam"}, actor: actors.user)

      %{against_moderator: against_moderator, against_other: against_other}
    end

    test "the reporter and moderators read a report; nobody reads one against themselves",
         %{actors: actors, against_moderator: against_moderator, against_other: against_other} do
      visible? = fn viewer, report ->
        match?({:ok, _}, Ash.get(Report, report.id, actor: actors[viewer]))
      end

      assert {visible?.(:user, against_other), visible?.(:other, against_other),
              visible?.(:moderator, against_other), visible?.(:moderator, against_moderator),
              visible?.(:admin, against_moderator)} == {true, false, true, false, true}
    end

    test "moderators review reports, but not one against themselves",
         %{actors: actors, against_moderator: against_moderator, against_other: against_other} do
      assert {can?(actors.user, {against_other, :review}),
              can?(actors.moderator, {against_other, :review}),
              can?(actors.moderator, {against_moderator, :review}),
              can?(actors.admin, {against_other, :review_silently})} ==
               {false, true, false, false}
    end

    test "only moderators list the queue", %{actors: actors, against_other: against_other} do
      queue = fn viewer ->
        Report
        |> Ash.Query.for_read(:queue, %{}, actor: actors[viewer])
        |> Ash.read!(page: [limit: 100])
        |> Map.fetch!(:results)
        |> Enum.map(& &1.id)
      end

      assert {queue.(:user), queue.(:moderator) |> Enum.member?(against_other.id)} == {[], true}
    end

    # Catches: open reports against since-deleted accounts filling the queue under no one.
    test "the queue leaves out reports against deleted accounts",
         %{actors: actors, against_other: against_other} do
      Ash.Seed.update!(against_other, %{target_id: nil})

      queue =
        Report
        |> Ash.Query.for_read(:queue, %{}, actor: actors.moderator)
        |> Ash.read!(page: [limit: 100])

      refute Enum.any?(queue.results, &(&1.id == against_other.id))
    end

    test "a user can't report themselves", %{actors: actors, users: users} do
      assert {:error, %Ash.Error.Invalid{}} =
               Ash.create(Report, %{target_id: users.user.id, reason_id: "spam"},
                 actor: actors.user
               )
    end
  end

  describe "flags" do
    test "only moderators list, add or remove flags", %{actors: actors} do
      flag = Ash.create!(Flag, %{type: "email", flag: "spam.test"}, authorize?: false)

      listed = fn viewer ->
        Flag
        |> Ash.Query.for_read(:search, %{}, actor: actors[viewer])
        |> Ash.read!(page: [limit: 100])
        |> Map.fetch!(:results)
        |> Enum.map(& &1.id)
      end

      assert {listed.(:user), listed.(:moderator)} == {[], [flag.id]}

      assert for(
               viewer <- [:user, :moderator],
               subject <- [{Flag, :create, %{type: "email", flag: "x.test"}}, {flag, :destroy}],
               do: can?(actors[viewer], subject)
             ) == [false, false, true, true]
    end
  end

  describe "appeals" do
    test "only a banned user appeals", %{actors: actors} do
      assert {can?(actors.user, {Appeal, :create, %{message: String.duplicate("a", 20)}}),
              can?(actors.banned, {Appeal, :create, %{message: String.duplicate("a", 20)}})} ==
               {false, true}
    end

    test "the appellant and admins read an appeal, moderators and others don't",
         %{actors: actors, users: users} do
      appeal =
        Ash.Seed.seed!(Appeal, %{user_id: users.banned.id, message: String.duplicate("a", 20)})

      visible? = fn viewer ->
        match?({:ok, _}, Ash.get(Appeal, appeal.id, actor: actors[viewer]))
      end

      assert {visible?.(:banned), visible?.(:admin), visible?.(:moderator), visible?.(:user)} ==
               {true, true, false, false}
    end
  end

  describe "age verification" do
    setup %{users: users} do
      {:ok, ban} =
        Ash.create(Event, %{type: :banned, user_id: users.banned.id, reason_id: "underage"},
          action: :record,
          authorize?: false
        )

      %{ban: ban}
    end

    test "only a user banned as underage, who hasn't passed a check, starts one",
         %{actors: actors, users: users} do
      Flirtual.Test.Accounts.ban!(users.other)

      Ash.create!(Event, %{type: :banned, user_id: users.other.id, reason_id: "spam"},
        action: :record,
        authorize?: false
      )

      other = Fixtures.reload!(users.other)

      assert {can?(actors.banned, {AgeVerification, :start, %{user_id: users.banned.id}}),
              can?(actors.banned, {AgeVerification, :start, %{user_id: users.user.id}}),
              can?(other, {AgeVerification, :start, %{user_id: other.id}}),
              can?(actors.user, {AgeVerification, :start, %{user_id: users.user.id}})} ==
               {true, false, false, false}
    end

    test "the user and moderators read a check, others don't", %{actors: actors, users: users} do
      check =
        Ash.create!(
          AgeVerification,
          %{user_id: users.user.id, provider: :apple, age_lower: 18, age_upper: nil},
          action: :record_age_range,
          actor: actors.user
        )

      visible? = fn viewer ->
        match?({:ok, _}, Ash.get(AgeVerification, check.id, actor: actors[viewer]))
      end

      assert {visible?.(:user), visible?.(:moderator), visible?.(:other)} == {true, true, false}
      assert users.user.id == check.user_id
    end

    test "nobody refreshes a check by hand", %{actors: actors} do
      assert can?(actors.admin, {AgeVerification, :refresh, %{}}) == false
    end
  end
end
