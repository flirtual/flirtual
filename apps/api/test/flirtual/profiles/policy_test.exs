defmodule Flirtual.Profiles.PolicyTest do
  @moduledoc """
  Who may read and change a profile, from the Bodyguard rules in `Flirtual.User.Profile.Policy`
  these policies replace: viewer × target → what the viewer gets.
  """
  use ExUnit.Case, async: false

  import Flirtual.Test.Profiles

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Profiles
  alias Flirtual.Profiles.{Profile, ProfilePreferences}
  alias Flirtual.Repo

  setup do
    :ok = Sandbox.checkout(Repo)
  end

  defp read(target, viewer),
    do: Profiles.get_profile!(target.id, actor: viewer, load: [:openness])

  defp visible(value), do: not is_struct(value, Ash.ForbiddenField)

  describe "reading private fields" do
    # Catches a field policy that ignores the target's privacy setting, or that treats every
    # viewer as a match.
    test "country follows the target's country privacy" do
      for {privacy, viewer_kind, expected} <- [
            {:everyone, :stranger, true},
            {:matches, :stranger, false},
            {:matches, :match, true},
            {:me, :match, false},
            {:me, :owner, true}
          ] do
        target =
          insert_user("country#{privacy}#{viewer_kind}",
            privacy: %{country: privacy},
            profile: %{country: Flirtual.Data.Country.get("ca")}
          )

        viewer = viewer(viewer_kind, target)

        assert {privacy, viewer_kind, visible(read(target, viewer).country)} ==
                 {privacy, viewer_kind, expected}
      end
    end

    # Catches kinks shown to a viewer who turned NSFW off, which the old rules never allowed.
    test "kinks need NSFW on both sides, then follow kinks privacy" do
      for {target_nsfw, viewer_nsfw, privacy, viewer_kind, expected} <- [
            {true, true, :everyone, :stranger, true},
            {true, false, :everyone, :stranger, false},
            {false, true, :everyone, :stranger, false},
            {true, true, :matches, :stranger, false},
            {true, true, :matches, :match, true},
            {false, false, :me, :owner, true}
          ] do
        name = "kinks#{target_nsfw}#{viewer_nsfw}#{privacy}#{viewer_kind}"
        target = insert_user(name, nsfw: target_nsfw, privacy: %{kinks: privacy})
        viewer = viewer(viewer_kind, target, nsfw: viewer_nsfw)

        assert {name, visible(read(target, viewer).kinks)} == {name, expected}
      end
    end

    # Catches contact details leaking to someone who isn't a match.
    test "vrchat, discord and facetime reach the owner, matches and moderators" do
      for {viewer_kind, expected} <- [
            {:stranger, false},
            {:match, true},
            {:moderator, true},
            {:owner, true}
          ] do
        target = insert_user("connections#{viewer_kind}", profile: %{discord: "someone"})
        viewer = viewer(viewer_kind, target)

        assert {viewer_kind, visible(read(target, viewer).discord)} == {viewer_kind, expected}
      end
    end

    # Catches the exact score, from which the answers can be worked out, reaching anyone else.
    test "personality scores are exact to their owner and only a sign to others" do
      target = insert_user("personality", profile: %{openness: 2})

      assert read(target, target).openness == 2
      assert read(target, insert_user("personalitystranger")).openness == 1
    end

    # The old `GET /profile/personality` answered anyone; the answers are now their owner's.
    test "personality answers are their owner's alone" do
      target = insert_user("answers", profile: %{question0: true})

      assert Profiles.get_profile!(target.id, actor: target).question0 == true

      refute visible(
               Profiles.get_profile!(target.id, actor: insert_user("answersstranger")).question0
             )
    end

    # Catches location, which places someone within 15 km, reaching anyone but its owner.
    test "geolocation is its owner's alone" do
      target = insert_user("geo", profile: %{longitude: 1.0, latitude: 2.0})

      assert read(target, target).longitude == 1.0
      refute visible(read(target, insert_user("geomoderator", tags: [:moderator])).longitude)
    end
  end

  describe "changing a profile" do
    # Catches a write policy that lets anyone but the owner, moderators included, edit it.
    test "only its owner may update a profile, its personality, prompts, filters, weights and location" do
      target = insert_user("owner")
      profile = Ash.get!(Profile, target.id, authorize?: false)

      for {viewer_kind, expected} <- [
            {:owner, true},
            {:stranger, false},
            {:match, false},
            {:moderator, false},
            {:admin, false}
          ] do
        viewer = viewer(viewer_kind, target)

        for action <- [
              :update,
              :update_personality,
              :update_prompts,
              :update_advanced_filters,
              :update_custom_weights,
              :update_geolocation
            ] do
          assert {viewer_kind, action, Ash.can?({profile, action}, viewer)} ==
                   {viewer_kind, action, expected}
        end
      end
    end

    # Catches profile colours, a premium feature, open to everyone.
    test "colours are for their owner, with premium" do
      for {name, premium, viewer_kind, expected} <- [
            {"colorspremium", true, :owner, true},
            {"colorsfree", false, :owner, false},
            {"colorsother", true, :stranger, false}
          ] do
        target = insert_user(name, premium: premium)
        profile = Ash.get!(Profile, target.id, authorize?: false)
        viewer = viewer(viewer_kind, target)

        assert {name, Ash.can?({profile, :update_colors}, viewer)} == {name, expected}
      end
    end

    # Catches someone else's age range or genders being rewritten, which reshapes their matches.
    test "only its owner may change matchmaking preferences" do
      target = insert_user("preferences")
      preferences = Ash.get!(ProfilePreferences, target.id, authorize?: false)

      for {viewer_kind, expected} <- [owner: true, stranger: false, moderator: false] do
        viewer = viewer(viewer_kind, target)

        assert {viewer_kind, Ash.can?({preferences, :update}, viewer)} ==
                 {viewer_kind, expected}
      end
    end
  end

  defp viewer(kind, target, options \\ [])
  defp viewer(:owner, target, _), do: target

  defp viewer(:match, target, options) do
    viewer = insert_user("#{target.slug}match", options)
    :ok = match(viewer, target)
    viewer
  end

  defp viewer(:stranger, target, options), do: insert_user("#{target.slug}stranger", options)

  defp viewer(tag, target, options) when tag in [:moderator, :admin],
    do: insert_user("#{target.slug}#{tag}", Keyword.put(options, :tags, [tag]))
end
