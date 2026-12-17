defmodule Flirtual.Profiles.ActionsTest do
  @moduledoc "What each profile write stores, read back, and the signals it emits."
  use ExUnit.Case, async: false

  import Ash.Signals.Test
  import Flirtual.Test.Profiles

  require Ash.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Moderation
  alias Flirtual.Moderation.Event
  alias Flirtual.Profiles
  alias Flirtual.Profiles.{AdvancedFilter, CustomWeights, ProfilePreferences}
  alias Flirtual.Repo

  setup do
    :ok = Sandbox.checkout(Repo)
    user = insert_user("actions#{System.unique_integer([:positive])}")
    %{user: user, profile: Profiles.get_profile!(user.id, actor: user)}
  end

  defp reload(user),
    do:
      Profiles.get_profile!(user.id,
        actor: user,
        load: [
          :prompts,
          :custom_weights,
          :openness,
          :conscientiousness,
          :agreeableness,
          :timezone
        ]
      )

  defp with_feature(feature, enabled, function) do
    features = Application.fetch_env!(:flirtual, :features)
    Application.put_env(:flirtual, :features, Keyword.put(features, feature, enabled))

    try do
      function.()
    after
      Application.put_env(:flirtual, :features, features)
    end
  end

  defp invalid_fields(result) do
    assert {:error, %Ash.Error.Invalid{errors: errors}} = result
    errors |> Enum.map(& &1.field) |> Enum.sort()
  end

  describe "update" do
    # Catches an update that stores nothing, or that doesn't tell search the profile changed.
    test "stores what it's given and emits user_changed", %{user: user, profile: profile} do
      user_id = user.id

      assert_emits_signal(Flirtual.Accounts.Signals, :user_changed, %{user_id: ^user_id}, fn ->
        Profiles.update_profile!(
          profile,
          %{
            display_name: "Ada",
            genders: ["woman", "she_her"],
            interests: ["anime"],
            country: "ca",
            timezone: "America/Toronto"
          },
          actor: user
        )
      end)

      profile = reload(user)

      assert {profile.display_name, Enum.map(profile.genders, & &1.id), profile.country,
              profile.timezone} == {"Ada", ["woman", "she_her"], "ca", "America/Toronto"}
    end

    # Catches the matchmaking rules the old changeset enforced going missing.
    test "refuses genders that are only pronouns, a short biography and an unknown country",
         %{user: user, profile: profile} do
      result =
        Profiles.update_profile(
          profile,
          %{genders: ["she_her"], biography: "<p>Too short.</p>", country: "zz"},
          actor: user
        )

      assert invalid_fields(result) == [:biography, :country, :genders]
    end

    # Catches a form step saved without a field it requires, as an empty display name.
    test "refuses to leave a required field blank", %{user: user, profile: profile} do
      result =
        Profiles.update_profile(profile, %{display_name: " ", required: [:display_name, :new]},
          actor: user
        )

      assert invalid_fields(result) == [:display_name, :new]
    end

    # Catches interests and custom interests counted apart, which let a profile pass 10.
    test "counts custom interests with interests", %{user: user, profile: profile} do
      custom = Enum.map(1..8, &"custom #{&1}")

      with_feature(:custom_interests?, true, fn ->
        result =
          Profiles.update_profile(
            profile,
            %{interests: ["anime", "art", "3d_modeling"], custom_interests: custom},
            actor: user
          )

        assert invalid_fields(result) == [:interests]
      end)
    end

    # Catches a form's stale value for a feature that's off overwriting what's stored.
    test "ignores fields whose feature is off", %{user: user, profile: profile} do
      with_feature(:playlists?, false, fn ->
        Profiles.update_profile!(
          profile,
          %{display_name: "Ada", playlist: "https://open.spotify.com/playlist/abc"},
          actor: user
        )
      end)

      assert {reload(user).display_name, reload(user).playlist} == {"Ada", nil}
    end

    # Bug: onboarding saved no games over no games, so the profile never counted as onboarded and
    # the app sent them back to its first step.
    test "refuses too few tags when they're sent unchanged", %{user: user, profile: profile} do
      with_feature(:vr_tags?, true, fn ->
        result =
          Profiles.update_profile(profile, %{games: [], platforms: [], interests: []}, actor: user)

        assert invalid_fields(result) == [:games, :interests, :platforms]
      end)

      with_feature(:vr_tags?, false, fn ->
        assert {:ok, _profile} =
                 Profiles.update_profile(
                   profile,
                   %{games: [], platforms: [], interests: ["anime"]},
                   actor: user
                 )
      end)
    end
  end

  # Catches a score summed the wrong way round: the third question of each trait counts against it.
  test "personality answers score each trait", %{user: user, profile: profile} do
    with_feature(:personality?, true, fn ->
      Profiles.update_personality!(
        profile,
        %{question0: true, question1: true, question2: false, question3: true, question5: true},
        actor: user
      )
    end)

    profile = reload(user)

    assert {profile.openness, profile.conscientiousness, profile.agreeableness} == {3, 0, nil}
  end

  # Catches a default gradient stored as custom colours, which would stop following the theme.
  test "colours are stored lowercased, and a default gradient as none" do
    user = insert_user("colors#{System.unique_integer([:positive])}", premium: true)
    profile = Profiles.get_profile!(user.id, actor: user)

    profile =
      Profiles.update_colors!(profile, %{color_1: "#AABBCC", color_2: "#112233"}, actor: user)

    assert {profile.color_1, profile.color_2} == {"#aabbcc", "#112233"}

    profile =
      Profiles.update_colors!(profile, %{color_1: "#FF8975", color_2: "#e9658b"}, actor: user)

    assert {profile.color_1, profile.color_2} == {nil, nil}
  end

  describe "update_geolocation" do
    # Catches the exact location being stored, or a fuzz far beyond 15 km.
    test "stores a point 5 to 15 km from the one given", %{user: user, profile: profile} do
      Profiles.update_geolocation!(profile, -79.38, 43.65, actor: user)
      profile = reload(user)

      distance =
        :math.sqrt(
          :math.pow((profile.latitude - 43.65) * 111, 2) +
            :math.pow((profile.longitude + 79.38) * 111 * :math.cos(43.65 * :math.pi() / 180), 2)
        )

      assert distance >= 4.9 and distance <= 15.1
    end

    # Catches the weekly limit, which stops someone triangulating others, not being applied.
    test "allows three changes a week, and clearing any time", %{user: user, profile: profile} do
      for _ <- 1..3, do: Profiles.update_geolocation!(profile, 0.0, 0.0, actor: user)

      assert {:error, error} = Profiles.update_geolocation(profile, 0.0, 0.0, actor: user)

      assert AshRest.Error.response(error) ==
               {429,
                %{
                  errors: [
                    %{
                      code: "geolocation_rate_limit",
                      message: "You can only update your location 3 times a week",
                      fields: []
                    }
                  ]
                }}

      Profiles.update_geolocation!(reload(user), nil, nil, actor: user)
      assert {reload(user).longitude, reload(user).latitude} == {nil, nil}
    end
  end

  # Catches prompts kept from before, or saved out of the order they were given in.
  test "prompts are replaced, in order", %{user: user, profile: profile} do
    Profiles.update_prompts!(
      profile,
      [%{prompt: "album_on_repeat", response: "one"}, %{prompt: "bet_you_cant", response: "two"}],
      actor: user
    )

    Profiles.update_prompts!(
      profile,
      [
        %{prompt: "favorite_character", response: "three"},
        %{prompt: "album_on_repeat", response: "four"}
      ],
      actor: user
    )

    assert Enum.map(reload(user).prompts, &{&1.prompt.id, &1.response}) == [
             {"favorite_character", "three"},
             {"album_on_repeat", "four"}
           ]
  end

  # Catches: a blank answer kept from before refusing the whole bio save, silently, since the
  # form has no field to show it on.
  test "blank prompt answers are left out", %{user: user, profile: profile} do
    Profiles.update_prompts!(
      profile,
      [
        %{prompt: "album_on_repeat", response: "  "},
        %{prompt: "bet_you_cant", response: "two"},
        %{prompt: "favorite_character", response: nil}
      ],
      actor: user
    )

    assert Enum.map(reload(user).prompts, &{&1.prompt.id, &1.response, &1.order}) == [
             {"bet_you_cant", "two", 0}
           ]
  end

  # Catches: a VRChat name crashing the save where no VRChat session runs (a fork, or dev
  # without credentials), rather than being kept as entered.
  test "a VRChat name is kept as entered without a VRChat session", %{
    user: user,
    profile: profile
  } do
    with_feature(:vrchat?, true, fn ->
      Profiles.update_profile!(profile, %{vrchat: "QATester"}, actor: user)
    end)

    assert {reload(user).vrchat, reload(user).vrchat_name} == {nil, "QATester"}
  end

  # Catches: saving no prompts screening their joined answers, an empty string the flag
  # lookup refuses, so onboarding without prompts fails.
  test "prompts can all be removed", %{user: user, profile: profile} do
    Profiles.update_prompts!(profile, [%{prompt: "album_on_repeat", response: "one"}],
      actor: user
    )

    Profiles.update_prompts!(profile, [], actor: user)

    assert reload(user).prompts == []
  end

  describe "update_custom_weights" do
    # Catches premium weights open to everyone, or the free location weight refused.
    test "without premium, only location changes", %{user: user, profile: profile} do
      Profiles.update_custom_weights!(profile, %{location: 2.0}, actor: user)
      assert reload(user).custom_weights.location == 2.0

      assert profile
             |> Profiles.update_custom_weights(%{games: 3.0}, actor: user)
             |> invalid_fields() == [:games]
    end

    # Catches an update that resets the weights it wasn't given.
    test "changes only the weights given" do
      user = insert_user("weights#{System.unique_integer([:positive])}", premium: true)
      profile = Profiles.get_profile!(user.id, actor: user)

      Profiles.update_custom_weights!(profile, %{games: 3.0}, actor: user)
      Profiles.update_custom_weights!(reload(user), %{location: 0.5}, actor: user)

      weights = Ash.get!(CustomWeights, user.id, authorize?: false)
      assert {weights.games, weights.location, weights.kinks} == {3.0, 0.5, 1.0}
    end
  end

  describe "update_advanced_filters" do
    # Catches filters added to the old ones instead of replacing them, or premium ones let through.
    test "replaces the filters, refusing premium categories without premium",
         %{user: user, profile: profile} do
      user_id = user.id

      with_feature(:advanced_filters?, true, fn ->
        assert_emits_signal(
          Flirtual.Profiles.Signals,
          :filters_changed,
          %{user_id: ^user_id},
          fn ->
            Profiles.update_advanced_filters!(
              profile,
              [%{kind: :include, category: :gender, value: "woman"}],
              actor: user
            )
          end
        )

        Profiles.update_advanced_filters!(
          profile,
          [%{kind: :exclude, category: :language, value: "EN"}],
          actor: user
        )

        assert {:error, _} =
                 Profiles.update_advanced_filters(
                   profile,
                   [%{kind: :include, category: :country, value: "ca"}],
                   actor: user
                 )
      end)

      assert Enum.map(
               Ash.read!(AdvancedFilter, authorize?: false),
               &{&1.kind, &1.category, &1.value}
             ) ==
               [{:exclude, :language, "en"}]
    end

    # Catches filters in a category that's been turned off being deleted by the next save.
    test "keeps filters in categories that are off" do
      premium = insert_user("filters#{System.unique_integer([:positive])}", premium: true)
      profile = Profiles.get_profile!(premium.id, actor: premium)

      with_feature(:advanced_filters?, true, fn ->
        Profiles.update_advanced_filters!(
          profile,
          [%{kind: :include, category: :game, value: "vrchat"}],
          actor: premium
        )

        with_feature(:vr_tags?, false, fn ->
          Profiles.update_advanced_filters!(
            profile,
            [%{kind: :include, category: :gender, value: "woman"}],
            actor: premium
          )
        end)
      end)

      assert AdvancedFilter
             |> Ash.read!(authorize?: false)
             |> Enum.map(&{&1.category, &1.value})
             |> Enum.sort() == [{:game, "vrchat"}, {:gender, "woman"}]
    end
  end

  describe "flag checks" do
    # Catches: moderation's checks crashing on, or skipping, a profile as Ash holds it, so a
    # flagged word, a flagged country or an 18-only age range never reaches moderators.
    test "a flagged word, a flagged country and an 18-only age range are flagged",
         %{user: user, profile: profile} do
      Moderation.create_flag!(:text, "zorbleflag", authorize?: false)
      Moderation.create_flag!(:country, "kp", authorize?: false)

      Profiles.update_profile!(profile, %{display_name: "zorbleflag fan", country: "kp"},
        actor: user
      )

      ProfilePreferences
      |> Ash.get!(user.id, authorize?: false)
      |> Profiles.update_preferences!(%{agemin: 18, agemax: 18}, actor: user)

      assert Event
             |> Ash.Query.filter(user_id == ^user.id)
             |> Ash.read!(authorize?: false)
             |> Enum.map(& &1.type)
             |> Enum.sort() == [:flagged_age_range, :flagged_country, :flagged_keyword]
    end
  end

  describe "update_preferences" do
    # Catches an age range under 18 being saved, or preferences changing without matchmaking hearing.
    test "stores the age range, refuses one under 18, and emits filters_changed", %{user: user} do
      user_id = user.id
      preferences = Ash.get!(ProfilePreferences, user.id, authorize?: false)

      assert_emits_signal(Flirtual.Profiles.Signals, :filters_changed, %{user_id: ^user_id}, fn ->
        Profiles.update_preferences!(preferences, %{agemin: 20, agemax: 30}, actor: user)
      end)

      assert preferences
             |> Profiles.update_preferences(%{agemin: 17}, actor: user)
             |> invalid_fields() == [:agemin]

      preferences = Ash.get!(ProfilePreferences, user.id, authorize?: false)
      assert {preferences.agemin, preferences.agemax} == {20, 30}
    end
  end
end
