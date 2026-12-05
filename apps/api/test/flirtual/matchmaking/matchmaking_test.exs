defmodule Flirtual.MatchmakingTest do
  # Behaviour of matchmaking as people meet it: who comes up in Discover and in what order,
  # what a like or pass does, and the daily limits. Runs against a real Manticore.
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Data.{Country, Gender, Interest, Language}
  alias Flirtual.{Matchmaking, Repo, Search, User}
  alias Flirtual.User.Profile.{Block, LikesAndPasses, Prospect}

  import Ecto.Query

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    clear_index()
    :ok
  end

  # The seam: everything below calls only these, so the same literals hold old code and new.

  defp clear_index do
    table = Application.fetch_env!(:flirtual, Flirtual.Search)[:table]
    Ecto.Adapters.SQL.query!(Search.Repo, "TRUNCATE RTINDEX #{table}", [], query_type: :text)
  end

  defp index_all, do: :ok = Search.reindex_all()

  defp compute(%User{} = viewer, kind), do: :ok = Matchmaking.compute_queue(load(viewer), kind)

  defp prospect_ids(%User{} = viewer, kind) do
    Prospect
    |> where([p], p.profile_id == ^viewer.id and p.kind == ^kind and is_nil(p.completed_at))
    |> order_by(asc: :position)
    |> select([p], {p.target_id, p.fallback})
    |> Repo.all()
  end

  defp queue(%User{} = viewer, kind) do
    case Matchmaking.queue_information(load(viewer), kind) do
      {:ok, queue} -> {:ok, queue}
      {:error, {_, reason}} -> {:error, reason}
    end
  end

  defp respond(%User{} = viewer, %User{} = target, type, kind) do
    case Matchmaking.respond(user: load(viewer), target_id: target.id, type: type, mode: kind) do
      {:ok, result} -> {:ok, Map.take(result, [:match, :match_kind])}
      {:error, reason, _reset_at} -> {:error, reason}
      {:error, {_, reason}} -> {:error, reason}
    end
  end

  defp undo(%User{} = viewer, kind) do
    case Matchmaking.undo(load(viewer), kind) do
      {:ok, _} -> :ok
      {:error, {_, reason}} -> {:error, reason}
    end
  end

  defp block(%User{} = viewer, %User{} = target) do
    {:ok, _} = Block.create(user: load(viewer), target: target)
    :ok
  end

  defp load(%User{id: id}), do: User |> Repo.get!(id) |> Repo.preload(User.default_assoc())

  # Fixtures, written as rows so they don't depend on any area's write path.

  defp user!(name, options) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    age = Keyword.fetch!(options, :age)

    user =
      Repo.insert!(%User{
        email: "#{name}@matchmaking.test",
        slug: "matchmaking#{name}",
        status: Keyword.get(options, :status, :visible),
        born_at: Date.add(Date.utc_today(), -(age * 365 + 100)),
        active_at: now,
        email_confirmed_at: now
      })

    preferences = Repo.insert!(Ecto.build_assoc(user, :preferences, %{nsfw: false}))
    Repo.insert!(Ecto.build_assoc(preferences, :email_notifications, %{}))
    Repo.insert!(Ecto.build_assoc(preferences, :push_notifications, %{}))
    Repo.insert!(Ecto.build_assoc(preferences, :privacy))

    profile =
      Repo.insert!(
        Ecto.build_assoc(user, :profile, %{
          display_name: name,
          genders: Enum.map(Keyword.fetch!(options, :genders), &Gender.get/1),
          interests: Enum.map(Keyword.get(options, :interests, []), &Interest.get/1),
          languages: Enum.map(Keyword.get(options, :languages, ["en"]), &Language.get/1),
          country: options |> Keyword.get(:country) |> then(&(&1 && Country.get(&1)))
        })
      )

    {agemin, agemax} = Keyword.get(options, :ages, {18, 60})

    Repo.insert!(
      Ecto.build_assoc(profile, :preferences, %{
        genders: Enum.map(Keyword.fetch!(options, :looking_for), &Gender.get/1),
        agemin: agemin,
        agemax: agemax
      })
    )

    user
  end

  defp like!(%User{} = from, %User{} = to) do
    Repo.insert!(%LikesAndPasses{profile_id: from.id, target_id: to.id, type: :like, kind: :love})
  end

  # A woman of 30 looking for men of 25 to 35, in the US, into deaf culture.
  defp viewer! do
    user!("viewer",
      age: 30,
      genders: ["woman"],
      looking_for: ["man"],
      ages: {25, 35},
      country: "us",
      interests: ["deaf"]
    )
  end

  defp man!(name, options \\ []),
    do: user!(name, Keyword.merge([age: 31, genders: ["man"], looking_for: ["woman"]], options))

  defp names(ids_and_fallbacks, users) do
    by_id = Map.new(users, &{&1.id, &1.slug})
    Enum.map(ids_and_fallbacks, fn {id, fallback} -> {by_id[id], fallback} end)
  end

  describe "prospects" do
    # Catches a scoring factor that's dropped or mis-weighted (country, shared interests, a
    # like received) and a filter that's lost (gender both ways, age, responses, blocks,
    # visibility), and fallback profiles that aren't kept behind every primary one.
    test "are the people who fit, best first, with those outside the age range last" do
      viewer = viewer!()

      shared_interest = man!("shared", country: "us", interests: ["deaf"])
      same_country = man!("country", country: "us")
      liked_viewer = man!("liker", country: "ca")
      stranger = man!("stranger", country: "ca", languages: ["fr"])
      older = man!("older", age: 45, country: "ca", languages: ["fr"])

      woman = user!("woman", age: 30, genders: ["woman"], looking_for: ["woman", "man"])
      wants_men = man!("wantsmen", looking_for: ["man"])
      passed = man!("passed", country: "us")
      blocker = man!("blocker", country: "us")
      hidden = man!("hidden", country: "us", status: :finished_profile)

      like!(liked_viewer, viewer)

      Repo.insert!(%LikesAndPasses{
        profile_id: viewer.id,
        target_id: passed.id,
        type: :pass,
        kind: :love
      })

      block(blocker, viewer)

      users = [
        viewer,
        shared_interest,
        same_country,
        liked_viewer,
        stranger,
        older,
        woman,
        wants_men,
        passed,
        blocker,
        hidden
      ]

      index_all()
      compute(viewer, :love)

      assert names(prospect_ids(viewer, :love), users) == [
               {"matchmakingshared", false},
               {"matchmakingcountry", false},
               {"matchmakingliker", false},
               {"matchmakingstranger", false},
               {"matchmakingolder", true}
             ]
    end
  end

  describe "advanced filters" do
    # Catches an include filter that doesn't narrow, an exclude filter on a multi-value field
    # that matches "any value not listed" instead of "none listed", and fallback ignoring them.
    test "keep the excluded out and put the rest of the includes first" do
      viewer = viewer!()

      canadian = man!("canadian", country: "ca")
      excluded = man!("excluded", country: "ca", interests: ["deaf", "avakin_life"])
      american = man!("american", country: "us")

      for {kind, category, value} <- [
            {:include, :country, "ca"},
            {:exclude, :interest, "avakin_life"}
          ] do
        Repo.insert!(%Flirtual.User.Profile.AdvancedFilter{
          profile_id: viewer.id,
          kind: kind,
          category: category,
          value: value
        })
      end

      index_all()
      compute(viewer, :love)

      assert names(prospect_ids(viewer, :love), [viewer, canadian, excluded, american]) == [
               {"matchmakingcanadian", false},
               {"matchmakingamerican", true},
               {"matchmakingexcluded", true}
             ]
    end
  end

  describe "the queue" do
    # Catches the queue exposing more than the next two, or losing them.
    test "shows the next two prospects and that they came from fallback or not" do
      viewer = viewer!()
      first = man!("first", country: "us", interests: ["deaf"])
      second = man!("second", country: "us")
      _third = man!("third", country: "ca", languages: ["fr"])

      index_all()
      compute(viewer, :love)

      assert {:ok, queue} = queue(viewer, :love)
      assert queue.next == [first.id, second.id]
      assert {queue.previous, queue.fallback, queue.can_undo} == {nil, false, false}
      assert queue.limits.likes == %{used: 0, max: 15}
      assert queue.limits.browses == %{used: 0, max: 30}
    end
  end

  describe "responding" do
    # Catches a match missed when the other person already liked back.
    test "a like back makes a match" do
      viewer = viewer!()
      liker = man!("liker")
      like!(liker, viewer)

      assert respond(viewer, liker, :like, :love) == {:ok, %{match: true, match_kind: :love}}
    end

    # Catches a match reported from a one-way like.
    test "a like nobody returned is no match" do
      viewer = viewer!()
      other = man!("other")

      assert respond(viewer, other, :like, :love) == {:ok, %{match: false, match_kind: nil}}
    end

    # Catches a second response to the same person counting again.
    test "the same person can't be answered twice" do
      viewer = viewer!()
      other = man!("other")

      assert {:ok, _} = respond(viewer, other, :pass, :love)
      assert respond(viewer, other, :like, :love) == {:error, :already_responded}
    end

    # Catches likes still going through to someone on either side of a block.
    test "is refused across a block" do
      viewer = viewer!()
      blocked = man!("blocked")
      block(viewer, blocked)

      assert respond(viewer, blocked, :like, :love) == {:error, :blocked}
    end

    # Catches the daily like limit not being enforced, or enforced one early.
    test "a free account gets fifteen likes a day" do
      viewer = viewer!()
      targets = for index <- 1..16, do: man!("target#{index}")

      Oban.Testing.with_testing_mode(:manual, fn ->
        for target <- Enum.take(targets, 15),
            do: assert({:ok, _} = respond(viewer, target, :like, :love))

        assert respond(viewer, List.last(targets), :like, :love) == {:error, :out_of_likes}
        assert {:ok, %{limits: %{likes: %{used: 15}}}} = queue(viewer, :love)
      end)
    end

    # Catches undo leaving the like counted or the person out of the queue, and undoing twice.
    test "undo takes the last response back, once" do
      viewer = viewer!()
      other = man!("other", country: "us")

      index_all()
      compute(viewer, :love)

      Oban.Testing.with_testing_mode(:manual, fn ->
        assert {:ok, _} = respond(viewer, other, :like, :love)
        assert {:ok, %{previous: previous, can_undo: true}} = queue(viewer, :love)
        assert previous == other.id

        assert undo(viewer, :love) == :ok
        assert {:ok, queue} = queue(viewer, :love)
        assert {queue.next, queue.can_undo, queue.limits.likes.used} == {[other.id], false, 0}

        assert undo(viewer, :love) == {:error, :already_undone}
      end)
    end
  end
end
