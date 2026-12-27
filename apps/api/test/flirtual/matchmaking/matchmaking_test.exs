defmodule Flirtual.MatchmakingTest do
  # Behaviour of matchmaking as people meet it: who comes up in Discover and in what order,
  # what a like or pass does, and the daily limits. Runs against a real Manticore.
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Matchmaking, Repo, Search}
  alias Flirtual.Accounts.User
  alias Flirtual.Matchmaking.LikesAndPasses
  alias Flirtual.Test.Accounts, as: Fixtures

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    clear_index()
    :ok
  end

  # The seam: everything below calls only these, so the same literals hold old code and new.

  defp clear_index do
    :ok = AshManticore.DataLayer.create_table(Search.Profile)
    table = Application.fetch_env!(:flirtual, Flirtual.Search)[:table]
    Ecto.Adapters.SQL.query!(Search.Repo, "TRUNCATE RTINDEX #{table}", [], query_type: :text)
  end

  # Indexes everyone, including whoever a signal already indexed on its own.
  defp index_all,
    do: :ok = User |> Ash.read!(authorize?: false) |> Enum.map(& &1.id) |> Search.Document.sync()

  defp compute(%User{} = viewer, kind) do
    viewer.id
    |> Matchmaking.open_queue!(kind)
    |> Ash.update!(%{}, action: :compute, authorize?: false)

    :ok
  end

  defp prospect_ids(%User{} = viewer, kind),
    do: Enum.map(Matchmaking.uncompleted(viewer.id, kind), &{&1.target_id, &1.fallback})

  defp queue(%User{} = viewer, kind) do
    case Matchmaking.get_queue(kind, actor: load(viewer)) do
      {:ok, queue} -> {:ok, plain(queue)}
      error -> refused(error)
    end
  end

  defp respond(%User{} = viewer, %User{} = target, type, kind) do
    case Matchmaking.respond(target.id, type, kind, actor: load(viewer)) do
      {:ok, response} -> {:ok, Map.take(response, [:match, :match_kind])}
      error -> refused(error)
    end
  end

  defp undo(%User{} = viewer, kind) do
    case Matchmaking.undo(kind, actor: load(viewer)) do
      {:ok, _} -> :ok
      error -> refused(error)
    end
  end

  defp block(%User{} = viewer, %User{} = target) do
    {:ok, _} = Matchmaking.block(target.id, actor: load(viewer))
    :ok
  end

  defp likes(%User{} = viewer) do
    LikesAndPasses
    |> Ash.Query.for_read(:received, %{}, actor: load(viewer))
    |> Ash.read!()
    |> Enum.map(& &1.profile_id)
  end

  defp refused({:error, %{errors: [%Matchmaking.Refused{code: code}]}}), do: {:error, code}

  defp plain(%DateTime{} = datetime), do: datetime
  defp plain(%_{} = struct), do: struct |> Map.from_struct() |> plain()
  defp plain(%{} = map), do: Map.new(map, fn {key, value} -> {key, plain(value)} end)
  defp plain(value), do: value

  defp load(%User{} = user), do: Fixtures.reload!(user)

  # Fixtures, written as rows so they don't depend on any area's write path.

  defp user!(name, options) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    age = Keyword.fetch!(options, :age)

    {agemin, agemax} = Keyword.get(options, :ages, {18, 60})

    Fixtures.user!(
      email: "#{name}@matchmaking.test",
      slug: "matchmaking#{name}",
      status: Keyword.get(options, :status, :visible),
      born_at: Date.add(Date.utc_today(), -(age * 365 + 100)),
      exact_active_at: now,
      email_confirmed_at: now,
      preferences: %{nsfw: false},
      profile: %{
        display_name: name,
        genders: Keyword.fetch!(options, :genders),
        interests: Keyword.get(options, :interests, []),
        languages: Keyword.get(options, :languages, ["en"]),
        country: Keyword.get(options, :country),
        latitude: options[:geolocation] && elem(options[:geolocation], 0),
        longitude: options[:geolocation] && elem(options[:geolocation], 1)
      },
      profile_preferences: %{
        genders: Keyword.fetch!(options, :looking_for),
        agemin: agemin,
        agemax: agemax
      }
    )
  end

  defp like!(%User{} = from, %User{} = to, minutes_ago \\ 0) do
    Ash.Seed.seed!(LikesAndPasses, %{
      profile_id: from.id,
      target_id: to.id,
      type: :like,
      kind: :love,
      created_at:
        DateTime.utc_now() |> DateTime.add(-minutes_ago, :minute) |> DateTime.truncate(:second)
    })
  end

  defp premium!(%User{} = user) do
    Ash.Seed.seed!(Flirtual.Billing.Entitlement, %{
      user_id: user.id,
      plan_id: "lifetime",
      kind: :one_time,
      store: :promotional
    })

    user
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
    by_id = Map.new(users, &{&1.id, &1.profile.slug})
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

      Ash.Seed.seed!(LikesAndPasses, %{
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

    # Catches a geolocated viewer's queue failing to compute: their score boosts same-country
    # people without a geolocation of their own, an expression Manticore must be able to run.
    test "a viewer with a geolocation still gets same-country people first" do
      viewer =
        user!("geoviewer",
          age: 30,
          genders: ["woman"],
          looking_for: ["man"],
          country: "us",
          geolocation: {40.7, -74.0}
        )

      same_country = man!("country", country: "us")
      stranger = man!("stranger", country: "ca")

      index_all()
      compute(viewer, :love)

      assert names(prospect_ids(viewer, :love), [viewer, same_country, stranger]) == [
               {"matchmakingcountry", false},
               {"matchmakingstranger", false}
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
        Ash.Seed.seed!(Flirtual.Profiles.AdvancedFilter, %{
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

  describe "the likes list" do
    # Catches a free account seeing who liked them, likes listed oldest first, and likes from
    # someone blocked, already answered, or no longer visible still listed.
    test "shows Premium accounts who's waiting on them, newest first" do
      viewer = viewer!()
      earlier = man!("earlier")
      later = man!("later")
      blocked = man!("blocked")
      answered = man!("answered")
      hidden = man!("hidden", status: :onboarded)

      like!(earlier, viewer, 10)
      like!(later, viewer, 5)
      for other <- [blocked, answered, hidden], do: like!(other, viewer)

      block(viewer, blocked)

      Oban.Testing.with_testing_mode(:manual, fn ->
        assert {:ok, _} = respond(viewer, answered, :like, :love)
      end)

      assert likes(viewer) == []
      assert likes(premium!(viewer)) == [later.id, earlier.id]
    end

    # Catches a free account seeing likers' avatars sharp, avatars of the wrong people, or the
    # newest liker's not drawn last, on top.
    test "previews the newest likers' avatars, blurred without Premium" do
      viewer = viewer!()
      earlier = man!("earlier")
      later = man!("later")

      for user <- [earlier, later] do
        Ash.Seed.seed!(Flirtual.Media.Image, %{
          id: Ash.UUID.generate(),
          original_file: "original-#{user.profile.slug}",
          external_id: "sharp-#{user.profile.slug}",
          blur_id: "blurred-#{user.profile.slug}",
          profile_id: user.id,
          order: 0
        })
      end

      like!(earlier, viewer, 10)
      like!(later, viewer, 5)

      thumbnails = fn viewer ->
        LikesAndPasses
        |> Ash.ActionInput.for_action(:preview, %{}, actor: load(viewer))
        |> Ash.run_action!()
        |> Map.fetch!(:thumbnails)
      end

      url = &Flirtual.Media.Storage.object_url(:content, &1)

      assert thumbnails.(viewer) ==
               [url.("blurred-matchmakingearlier/blur"), url.("blurred-matchmakinglater/blur")]

      assert thumbnails.(premium!(viewer)) ==
               [url.("sharp-matchmakingearlier/icon"), url.("sharp-matchmakinglater/icon")]
    end

    # Catches a homie listed, counted or matched apart from likes once Homie Mode is off, or
    # someone who answered in both modes listed twice.
    test "counts homies as likes while Homie Mode is off" do
      features = Application.fetch_env!(:flirtual, :features)
      Application.put_env(:flirtual, :features, Keyword.put(features, :homie_mode?, false))
      on_exit(fn -> Application.put_env(:flirtual, :features, features) end)

      viewer = premium!(viewer!())
      homie = man!("homie")
      both = man!("both")

      Ash.Seed.seed!(LikesAndPasses, %{
        profile_id: homie.id,
        target_id: viewer.id,
        type: :like,
        kind: :friend
      })

      like!(both, viewer, 5)

      Ash.Seed.seed!(LikesAndPasses, %{
        profile_id: both.id,
        target_id: viewer.id,
        type: :like,
        kind: :friend
      })

      received = fn arguments ->
        LikesAndPasses
        |> Ash.Query.for_read(:received, arguments, actor: load(viewer))
        |> Ash.read!()
        |> Enum.map(&{&1.profile_id, &1.kind})
        |> Enum.sort()
      end

      assert received.(%{}) == Enum.sort([{homie.id, :love}, {both.id, :love}])
      assert received.(%{kind: :love}) == received.(%{})
      assert received.(%{kind: :friend}) == []

      preview =
        LikesAndPasses
        |> Ash.ActionInput.for_action(:preview, %{}, actor: load(viewer))
        |> Ash.run_action!()

      assert {preview.love, preview.friend} == {2, 0}

      Oban.Testing.with_testing_mode(:manual, fn ->
        assert respond(viewer, homie, :like, :love) == {:ok, %{match: true, match_kind: :love}}
      end)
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

  describe "the gender filter" do
    defp newcomer!(looking_for),
      do: user!("newcomer", age: 30, genders: ["woman"], looking_for: looking_for)

    defp everyone! do
      wants_all = ["man", "woman", "other"]

      for {name, genders} <- [
            {"man", ["man"]},
            {"transman", ["trans_man"]},
            {"pronounman", ["man", "he_him"]},
            {"woman", ["woman"]},
            {"nonbinary", ["nonbinary"]},
            {"nonbinaryman", ["man", "nonbinary"]}
          ],
          into: %{},
          do: {name, user!(name, age: 31, genders: genders, looking_for: wants_all)}
    end

    defp queued(viewer, people) do
      ids = viewer |> prospect_ids(:love) |> Enum.map(&elem(&1, 0))
      for {name, %{id: id}} <- people, id in ids, into: MapSet.new(), do: name
    end

    # Catches men reaching someone looking for women and others. Someone who's both a man and
    # nonbinary counts as other too.
    test "keeps men from someone looking for women and others" do
      viewer = newcomer!(["woman", "other"])
      people = everyone!()

      index_all()
      compute(viewer, :love)

      assert queued(viewer, people) == MapSet.new(["woman", "nonbinary", "nonbinaryman"])
    end

    # Catches signup queueing people of every gender before asking whom they want to meet, the
    # first of whom then stays at the head of their queue.
    test "holds for a queue first computed during signup" do
      viewer = newcomer!([])
      people = everyone!() |> Map.take(["man", "transman", "pronounman"])

      index_all()
      :ok = Flirtual.Profiles.matching_changed(viewer.id, authorize?: false)
      assert queued(viewer, people) == MapSet.new()

      looking_for!(viewer, ["woman", "other"])
      assert queued(viewer, people) == MapSet.new()
    end

    # Catches a recompute that searched while the preference changed trying again with the old
    # one, and so queueing the people it no longer allows.
    test "holds when the preference changes during a recompute" do
      viewer = newcomer!(["man"])
      people = everyone!()
      index_all()

      test = self()
      handler = "change-preference-#{System.unique_integer()}"

      # As the search comes back, once; its score adds a random factor.
      :telemetry.attach(
        handler,
        Search.Repo.config()[:telemetry_prefix] ++ [:query],
        fn _event, _measurements, %{query: query}, _config ->
          if self() == test and String.downcase(query) =~ "rand()" do
            :telemetry.detach(handler)
            Ash.Seed.update!(preferences(viewer), %{genders: ["woman", "other"]})

            viewer.id
            |> Matchmaking.open_queue!(:love)
            |> Ash.update!(%{filters_updated_at: DateTime.utc_now()},
              action: :set,
              authorize?: false
            )

            send(test, :preference_changed)
          end
        end,
        nil
      )

      on_exit(fn -> :telemetry.detach(handler) end)
      compute(viewer, :love)

      assert_received :preference_changed
      assert queued(viewer, people) == MapSet.new(["woman", "nonbinary", "nonbinaryman"])
    end

    defp preferences(viewer),
      do: Ash.load!(load(viewer).profile, :preferences, authorize?: false).preferences

    defp looking_for!(viewer, genders) do
      viewer
      |> preferences()
      |> Flirtual.Profiles.update_preferences!(%{genders: genders}, actor: load(viewer))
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

    # Catches responses from someone with a warning to read, or a refusal the app can't tell
    # apart, so it never shows them the warning.
    test "is refused, saying why, while a warning waits to be read" do
      viewer = Ash.Seed.update!(viewer!(), %{moderator_message: "Be kind"})
      other = man!("other")

      assert {:error, %{errors: [%Flirtual.Moderation.Errors.WarningUnacknowledged{}]}} =
               Matchmaking.respond(other.id, :like, :love, actor: load(viewer))
    end

    # Catches likes still going through to someone on either side of a block.
    test "is refused across a block" do
      viewer = viewer!()
      blocked = man!("blocked")
      block(viewer, blocked)

      assert respond(viewer, blocked, :like, :love) == {:error, :blocked}
    end

    # Catches a response counted toward the wrong total, or none: the totals cap how much a
    # new account may browse.
    test "a like and a pass each count toward the account's totals" do
      viewer = viewer!()
      liked = man!("liked")
      passed = for name <- ["passed1", "passed2"], do: man!(name)

      Oban.Testing.with_testing_mode(:manual, fn ->
        assert {:ok, _} = respond(viewer, liked, :like, :love)
        for other <- passed, do: assert({:ok, _} = respond(viewer, other, :pass, :love))
      end)

      stored = load(viewer)
      assert {stored.likes_count, stored.passes_count} == {1, 2}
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

    # Catches: answering or undoing without the queue that follows, so every swipe waits on a
    # second request for it.
    test "answering and undoing each come back with the queue after them" do
      viewer = viewer!()
      other = man!("other", country: "us")

      index_all()
      compute(viewer, :love)

      Oban.Testing.with_testing_mode(:manual, fn ->
        assert {:ok, %{queue: answered}} =
                 Matchmaking.respond(other.id, :like, :love, actor: load(viewer))

        assert {answered.previous, answered.can_undo, answered.limits.likes.used} ==
                 {other.id, true, 1}

        assert {:ok, %{queue: undone}} = Matchmaking.undo(:love, actor: load(viewer))
        assert {undone.next, undone.can_undo, undone.limits.likes.used} == {[other.id], false, 0}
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

  describe "the index" do
    # Catches a column change that keeps the table name: a deploy would then write documents a
    # table created by the release before can't hold. Columns as `profiles_v2` was created.
    test "has profiles_v2's columns" do
      :ok = AshManticore.DataLayer.drop_table(Search.Profile)
      :ok = AshManticore.DataLayer.create_table(Search.Profile)
      table = Application.fetch_env!(:flirtual, Flirtual.Search)[:table]

      %{rows: rows} =
        Ecto.Adapters.SQL.query!(Search.Repo, "DESCRIBE #{table}", [], query_type: :text)

      assert Map.new(rows, fn [field, type | _] -> {field, type} end) == %{
               "id" => "bigint",
               "uid" => "string",
               "dob" => "bigint",
               "active_at" => "bigint",
               "agemin" => "bigint",
               "agemax" => "bigint",
               "openness" => "bigint",
               "conscientiousness" => "bigint",
               "agreeableness" => "bigint",
               "tags" => "mva64",
               "tags_lf" => "mva64",
               "country" => "bigint",
               "languages" => "mva64",
               "boosts" => "mva64",
               "nsfw" => "bool",
               "hidden_from_nonvisible" => "bool",
               "tz_norm" => "bigint",
               "has_geo" => "bool",
               "lat" => "float",
               "lon" => "float",
               "like_multiplier" => "float"
             }
    end
  end

  describe "a profile's fields" do
    defp filled! do
      Fixtures.user!(
        preferences: %{nsfw: true},
        profile: %{
          country: "ca",
          stored_timezone: "America/Toronto",
          openness_score: 5,
          conscientiousness_score: -3,
          relationship_types: ["serious"],
          monopoly: :monogamous,
          domsub: :dominant
        }
      )
    end

    # Catches a field read under a name the profile doesn't have, which drops it from the
    # document without an error. Toronto is UTC-5 with daylight saving: -10 half-hours, plus one.
    test "reach the search document" do
      document =
        filled!()
        |> Ash.load!(Search.Document.load(), authorize?: false)
        |> Search.Document.encode()

      assert Map.take(document, [
               :country,
               :tz_norm,
               :openness,
               :conscientiousness,
               :agreeableness
             ]) ==
               %{
                 country: "ca",
                 tz_norm: -9,
                 openness: 5,
                 conscientiousness: -3,
                 agreeableness: 99
               }

      assert Enum.sort(document.boosts) == [
               "country:ca",
               "domsub:dominant",
               "monopoly:monogamous",
               "personality:freespirited",
               "personality:openminded",
               "public-domsub:dominant",
               "rel:serious"
             ]
    end

    # Catches the same for the viewer's side: their own timezone, personality and relationship
    # types never weighing on whom they're shown.
    test "weigh on the viewer's prospects" do
      user = Ash.load!(filled!(), Matchmaking.Query.load(), authorize?: false)
      factors = Matchmaking.Query.build(user, :love).factors

      assert [{:tz, -9, _}] = Enum.filter(factors, &match?({:tz, _, _}, &1))
      assert {:personality, %{openness: 5, conscientiousness: -3}, 4.5} in factors
      assert {:token, "rel:serious", 2} in factors
      assert {:token, "domsub:submissive", 3} in factors
    end
  end

  describe "signals" do
    # Catches `user_changed` not reaching the index (a profile edit never searchable), a hidden
    # user left in the index, or left in queues computed before they were hidden.
    test "user_changed indexes a visible user, and drops them everywhere once hidden" do
      viewer = viewer!()
      other = man!("other", country: "us")

      :ok = Flirtual.Accounts.user_changed(other.id, authorize?: false)
      assert indexed?(other)

      compute(viewer, :love)
      assert prospect_ids(viewer, :love) == [{other.id, false}]

      Ash.Seed.update!(other, %{status: :onboarded})
      :ok = Flirtual.Accounts.user_changed(other.id, authorize?: false)

      refute indexed?(other)
      assert prospect_ids(viewer, :love) == []
    end

    # Catches a match that never opens a conversation, and an unmatch that leaves it open.
    test "a match opens the pair's conversation, and unmatching closes it" do
      viewer = viewer!()
      liker = man!("liker")
      like!(liker, viewer)

      assert {:ok, %{match: true, conversation_id: conversation_id}} =
               Matchmaking.respond(liker.id, :like, :love, actor: load(viewer))

      assert open_participants(conversation_id) == 2

      assert :ok = Matchmaking.unmatch(liker.id, actor: load(viewer))
      assert open_participants(conversation_id) == 0
    end

    # Catches: someone blocking themselves, hiding themselves from their own queue and likes.
    test "blocking yourself is refused" do
      viewer = viewer!()

      assert refused(Matchmaking.block(viewer.id, actor: load(viewer))) ==
               {:error, :cannot_block_self}
    end

    # Catches: a block, or the report that blocks, leaving the conversation open, as only
    # unmatching closed it.
    test "blocking, or reporting, closes the pair's conversation" do
      viewer = viewer!()

      for {name, close} <- [
            blocked: &block(viewer, &1),
            reported:
              &Ash.create!(Flirtual.Moderation.Report, %{target_id: &1.id, reason_id: "spam"},
                actor: load(viewer)
              )
          ] do
        liker = man!(to_string(name))
        like!(liker, viewer)

        {:ok, %{conversation_id: conversation_id}} =
          Matchmaking.respond(liker.id, :like, :love, actor: load(viewer))

        close.(liker)
        assert open_participants(conversation_id) == 0
      end
    end

    # Catches: a block that leaves both people in the TalkJS conversation, so they can still
    # message each other there.
    test "blocking takes both people out of the TalkJS conversation" do
      alias Flirtual.{LegacyShortUUID, Talkjs}

      viewer = viewer!()
      blocked = man!("blocked")
      config = Application.get_env(:flirtual, Talkjs)
      on_exit(fn -> Application.put_env(:flirtual, Talkjs, config) end)

      Application.put_env(:flirtual, Talkjs,
        app_id: "app",
        access_token: "secret",
        req_options: [plug: {Req.Test, Talkjs}, retry: false]
      )

      test = self()

      Req.Test.stub(Talkjs, fn conn ->
        send(test, {:talkjs, conn.method, conn.request_path})
        Req.Test.json(conn, %{})
      end)

      block(viewer, blocked)

      conversation_id = Talkjs.new_conversation_id(viewer.id, blocked.id)

      expected =
        for user <- [viewer, blocked],
            do:
              "/v1/app/conversations/#{conversation_id}/participants/" <>
                LegacyShortUUID.decode!(user.id)

      assert Enum.sort(for {:talkjs, "DELETE", path} <- drain(), do: path) == Enum.sort(expected)
    end

    # Catches: an undo that ends a match without naming its conversation, so the app keeps it
    # listed, or one that names a conversation when no match ended.
    test "undoing a match names its conversation" do
      viewer = viewer!()
      [liker, other] = [man!("liker"), man!("other")]
      like!(liker, viewer)

      {:ok, %{conversation_id: conversation_id}} =
        Matchmaking.respond(liker.id, :like, :love, actor: load(viewer))

      {:ok, matched} = Matchmaking.undo(:love, actor: load(viewer))
      {:ok, _} = Matchmaking.respond(other.id, :like, :love, actor: load(viewer))
      {:ok, unmatched} = Matchmaking.undo(:love, actor: load(viewer))

      assert {matched.conversation_id, unmatched.conversation_id} == {conversation_id, nil}
    end
  end

  defp indexed?(%User{id: id}),
    do: match?({:ok, %{}}, Ash.get(Search.Profile, Search.Document.hash(id), error?: false))

  defp open_participants(conversation_id) do
    import Ecto.Query, only: [from: 2]

    Repo.aggregate(
      from(participant in Flirtual.Chat.Participant,
        where: participant.conversation_id == ^conversation_id and is_nil(participant.left_at)
      ),
      :count
    )
  end

  defp drain do
    receive do
      message -> [message | drain()]
    after
      0 -> []
    end
  end
end
