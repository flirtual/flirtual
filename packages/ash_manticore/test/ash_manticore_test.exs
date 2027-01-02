defmodule AshManticoreTest do
  use ExUnit.Case, async: false

  require Ash.Query

  alias AshManticore.Test.{Profile, Repo}

  setup_all do
    :ok = AshManticore.DataLayer.drop_table(Profile)
    :ok = AshManticore.DataLayer.create_table(Profile)
    :ok
  end

  setup do
    Ecto.Adapters.SQL.query!(Repo, "DELETE FROM ash_manticore_profiles WHERE id > 0")
    :ok
  end

  defp create!(attributes) do
    Ash.create!(Profile, Map.put_new(attributes, :uid, "user #{attributes.id}"))
  end

  defp ids(query) do
    query |> Ash.read!() |> Enum.map(& &1.id)
  end

  defp by_id, do: Ash.Query.sort(Profile, :id)

  test "create_table makes a real-time table typed from the attributes" do
    %{rows: rows} = Ecto.Adapters.SQL.query!(Repo, "DESC ash_manticore_profiles")

    assert Enum.map(rows, &Enum.take(&1, 2)) == [
             ["id", "bigint"],
             ["uid", "string"],
             ["dob", "bigint"],
             ["active_at", "bigint"],
             ["agemin", "bigint"],
             ["agemax", "bigint"],
             ["openness", "bigint"],
             ["conscientiousness", "bigint"],
             ["agreeableness", "bigint"],
             ["country", "bigint"],
             ["tz_norm", "bigint"],
             ["tags", "mva64"],
             ["tags_lf", "mva64"],
             ["languages", "mva64"],
             ["boosts", "mva64"],
             ["nsfw", "bool"],
             ["hidden_from_nonvisible", "bool"],
             ["has_geo", "bool"],
             ["lat", "float"],
             ["lon", "float"],
             ["like_multiplier", "float"]
           ]
  end

  test "a created document reads back as it was written" do
    create!(%{
      id: 9_223_372_036_854_775_807,
      uid: "o'brien \\ 'quoted'",
      openness: -3,
      tags: [1, 9_223_372_036_854_775_807],
      tags_lf: [],
      nsfw: true,
      lat: 1.5
    })

    assert [profile] = Ash.read!(Profile)
    assert profile.id == 9_223_372_036_854_775_807
    assert profile.uid == "o'brien \\ 'quoted'"
    assert profile.openness == -3
    assert profile.tags == [1, 9_223_372_036_854_775_807]
    assert profile.tags_lf == []
    assert profile.nsfw == true
    assert profile.has_geo == false
    assert profile.lat == 1.5
  end

  test "create refuses an id that already exists" do
    create!(%{id: 1, uid: "first"})

    assert {:error, _} = Ash.create(Profile, %{id: 1, uid: "second"})
    assert [%{uid: "first"}] = Ash.read!(Profile)
  end

  test "upsert replaces the stored document" do
    Ash.create!(Profile, %{id: 1, uid: "first", tags: [1, 2], country: 5}, action: :upsert)
    Ash.create!(Profile, %{id: 1, uid: "second", country: 6}, action: :upsert)

    assert [%{id: 1, uid: "second", tags: [], country: 6}] = Ash.read!(Profile)
  end

  test "a bulk upsert replacing every field replaces the stored documents" do
    create!(%{id: 1, uid: "first", tags: [1]})

    %Ash.BulkResult{status: :success} =
      Ash.bulk_create([%{id: 1, uid: "second"}, %{id: 2, uid: "new"}], Profile, :replace,
        return_errors?: true
      )

    assert [%{id: 1, uid: "second", tags: []}, %{id: 2, uid: "new"}] =
             Profile |> Ash.Query.sort(:id) |> Ash.read!()
  end

  test "an upsert that keeps some stored fields is refused" do
    create!(%{id: 1, uid: "first", tags: [1]})

    assert {:error, error} =
             Ash.create(Profile, %{id: 1, uid: "first", country: 2}, action: :upsert_country)

    assert Exception.message(error) =~ "replace the whole document"
    assert [%{country: 0, tags: [1]}] = Ash.read!(Profile)
  end

  test "bulk create writes every row" do
    %Ash.BulkResult{status: :success} =
      Ash.bulk_create(
        [%{id: 1, uid: "a"}, %{id: 2, uid: "b", tags: [3]}, %{id: 3, uid: "c"}],
        Profile,
        :create
      )

    assert ids(by_id()) == [1, 2, 3]
  end

  describe "filters" do
    setup do
      create!(%{
        id: 1,
        uid: "o'brien",
        openness: -2,
        country: 1,
        tags: [1, 2],
        languages: [10, 20],
        agemin: 25
      })

      create!(%{
        id: 2,
        uid: "b",
        openness: 0,
        country: 2,
        nsfw: true,
        languages: [30],
        agemin: 35
      })

      create!(%{
        id: 3,
        uid: "c",
        openness: 3,
        country: 3,
        tags: [2, 3],
        languages: [],
        agemin: 18
      })

      :ok
    end

    test "select the matching documents" do
      for {filter, expected} <- [
            {Ash.Query.filter(by_id(), nsfw == true), [2]},
            {Ash.Query.filter(by_id(), nsfw), [2]},
            {Ash.Query.filter(by_id(), 0 > openness), [1]},
            {Ash.Query.filter(by_id(), openness < 0), [1]},
            {Ash.Query.filter(by_id(), openness >= 0 and agemin <= 30), [3]},
            {Ash.Query.filter(by_id(), country in [1, 3]), [1, 3]},
            {Ash.Query.filter(by_id(), not (country == 1)), [2, 3]},
            {Ash.Query.filter(by_id(), country == 1 or nsfw == true), [1, 2]},
            {Ash.Query.filter(by_id(), uid == "o'brien"), [1]},
            {Ash.Query.filter(by_id(), has(tags, 2)), [1, 3]},
            {Ash.Query.filter(by_id(), intersects(languages, [10, 30])), [1, 2]},
            {Ash.Query.filter(by_id(), not intersects(languages, [10])), [2, 3]},
            {Ash.Query.filter(by_id(), exp(type(openness, :float)) > 1.0), [3]},
            {Ash.Query.filter(by_id(), abs(openness) >= 2), [1, 3]},
            {Ash.Query.filter(by_id(), if(has(tags, 3), do: 1, else: 0) == 1 or country == 2),
             [2, 3]}
          ] do
        assert {inspect(filter.filter), ids(filter)} == {inspect(filter.filter), expected}
      end
    end
  end

  describe "a weighted score" do
    setup do
      create!(%{id: 1, boosts: [5], active_at: 1_000_000})
      create!(%{id: 2, boosts: [], active_at: 1_000_000 - 1_209_600})
      create!(%{id: 3, boosts: [5], active_at: 1_000_000 - 2 * 1_209_600, has_geo: true})
      :ok
    end

    test "is loaded and sorted on" do
      arguments = %{boost: 5, boost_weight: 2.0, now: 1_000_000, active_weight: 1.0}

      profiles =
        Profile
        |> Ash.Query.load(score: arguments)
        |> Ash.Query.sort(score: {arguments, :desc})
        |> Ash.read!()

      assert Enum.map(profiles, &{&1.id, &1.boosts, Float.round(&1.score, 4)}) == [
               {1, [5], 3.0},
               {3, [5], 2.25},
               {2, [], 0.5}
             ]
    end

    test "may negate a column" do
      boosts =
        Profile
        |> Ash.Query.load(missing_geo_boost: %{boost: 5})
        |> Ash.Query.sort(:id)
        |> Ash.read!()
        |> Enum.map(&{&1.id, &1.missing_geo_boost})

      assert boosts == [{1, 1.0}, {2, 0.0}, {3, 0.0}]
    end

    test "draws rand() per row" do
      scores =
        Profile
        |> Ash.Query.load(score: %{boost: 5, random_weight: 1.0})
        |> Ash.read!()
        |> Enum.map(& &1.score)

      assert Enum.all?(scores, &(&1 >= 0.0 and &1 < 1.0))
      assert length(Enum.uniq(scores)) == 3
    end
  end

  test "geodist measures kilometres between points in degrees" do
    create!(%{id: 1, lat: 43.6532, lon: -79.3832})
    create!(%{id: 2, lat: 45.5019, lon: -73.5674})
    create!(%{id: 3, lat: 49.2827, lon: -123.1207})

    near_montreal = Ash.Query.filter(by_id(), geodist(lat, lon, 45.5019, -73.5674) < 600.0)

    assert ids(near_montreal) == [1, 2]
  end

  describe "limits" do
    setup do
      Ash.bulk_create(Enum.map(1..25, &%{id: &1, uid: "u#{&1}"}), Profile, :create)
      :ok
    end

    test "a read without a limit returns every row" do
      assert length(Ash.read!(Profile)) == 25
    end

    test "limit and offset page through the sort" do
      assert ids(by_id() |> Ash.Query.limit(2) |> Ash.Query.offset(3)) == [4, 5]
    end

    test "an offset past max_matches reads nothing rather than failing" do
      assert ids(by_id() |> Ash.Query.limit(5) |> Ash.Query.offset(1500)) == []
    end

    test "an offset without a limit reads the rows after it" do
      assert ids(Ash.Query.offset(by_id(), 22)) == [23, 24, 25]
      assert ids(Ash.Query.offset(by_id(), 1500)) == []
    end

    test "OPTION settings come from the query context" do
      query = Ash.Query.set_context(by_id(), %{data_layer: %{option: [max_matches: 3]}})
      assert ids(query) == [1, 2, 3]
    end
  end

  test "update writes the changed attributes" do
    profile = create!(%{id: 1, uid: "a", tags: [1]})
    create!(%{id: 2, uid: "b", tags: [1]})

    Ash.update!(profile, %{uid: "it's new", tags: [7, 8]})

    assert [%{id: 1, uid: "it's new", tags: [7, 8]}, %{id: 2, uid: "b", tags: [1]}] =
             Ash.read!(by_id())
  end

  test "updating a destroyed document fails" do
    profile = create!(%{id: 1, uid: "a"})
    Ash.destroy!(profile)

    assert {:error, %Ash.Error.Invalid{errors: [%Ash.Error.Changes.StaleRecord{}]}} =
             Ash.update(profile, %{uid: "b"})
  end

  test "destroy removes only that document" do
    profile = create!(%{id: 1, uid: "a"})
    create!(%{id: 2, uid: "b"})

    Ash.destroy!(profile)

    assert ids(Profile) == [2]

    assert {:error, %Ash.Error.Invalid{errors: [%Ash.Error.Changes.StaleRecord{}]}} =
             Ash.destroy(profile)
  end
end
