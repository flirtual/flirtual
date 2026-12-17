defmodule Flirtual.Profiles.Profile do
  @moduledoc """
  A user's profile. Readable wherever its user is; its private fields follow the user's privacy
  settings and whether the viewer is a match.
  """
  use Ash.Resource,
    domain: Flirtual.Profiles,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource, AshRateLimiter]

  alias Flirtual.Accounts.{Preferences, Privacy, User}
  alias Flirtual.Checks
  alias Flirtual.Profiles.{Changes, Validations}
  alias Flirtual.Matchmaking.LikesAndPasses
  alias Flirtual.Media.Image
  alias Flirtual.Profiles.{AdvancedFilter, CustomWeights, ProfilePreferences, Prompt}
  alias Flirtual.Types.Entries

  alias Flirtual.LegacyShortUUID

  alias Flirtual.Data

  @questions Enum.map(0..8, &:"question#{&1}")

  @requirable [
    :slug,
    :display_name,
    :biography,
    :new,
    :domsub,
    :monopoly,
    :country,
    :relationship_types,
    :languages,
    :discord,
    :facetime,
    :playlist,
    :vrchat
  ]

  rest do
    load [:openness, :conscientiousness, :agreeableness, :timezone]
    includes [:images, :prompts, :preferences, :custom_weights, :advanced_filters]
  end

  postgres do
    table "profiles"
    repo Flirtual.Repo

    migration_types slug: :citext,
                    domsub: :citext,
                    monopoly: :citext,
                    country: :citext,
                    relationship_types: {:array, :citext},
                    languages: {:array, :citext},
                    custom_interests: {:array, :citext},
                    openness_score: :integer,
                    conscientiousness_score: :integer,
                    agreeableness_score: :integer,
                    stored_timezone: {:varchar, 255},
                    color_1: {:varchar, 255},
                    color_2: {:varchar, 255}

    references do
      reference :user, on_delete: :delete
    end
  end

  field_policies do
    field_policy [
      :slug,
      :display_name,
      :biography,
      :new,
      :monopoly,
      :relationship_types,
      :languages,
      :custom_interests,
      :genders,
      :interests,
      :games,
      :platforms,
      :vrchat_name,
      :playlist,
      :color_1,
      :color_2
    ] do
      authorize_if always()
    end

    field_policy [:longitude, :latitude, :timezone, :updated_at] do
      description "the profile's owner"
      authorize_if expr(user_id == ^actor(:id))
    end

    field_policy :country do
      description "the owner, and others as their country privacy setting allows"
      authorize_if expr(user_id == ^actor(:id))
      authorize_if expr(country_visibility == :everyone)
      authorize_if expr(country_visibility == :matches and matched)
    end

    field_policy [:openness, :conscientiousness, :agreeableness] do
      description "the owner, and others as their personality privacy setting allows"
      authorize_if expr(user_id == ^actor(:id))
      authorize_if expr(personality_visibility == :everyone)
      authorize_if expr(personality_visibility == :matches and matched)
    end

    field_policy :sexualities do
      description "the owner, and others as their sexuality privacy setting allows"
      authorize_if expr(user_id == ^actor(:id))
      authorize_if expr(sexuality_visibility == :everyone)
      authorize_if expr(sexuality_visibility == :matches and matched)
    end

    field_policy [:kinks, :domsub] do
      description "the owner, and viewers with NSFW on, of an NSFW profile, as its kinks privacy setting allows"
      authorize_if expr(user_id == ^actor(:id))
      forbid_unless expr(nsfw and ^actor([:preferences, :nsfw]) == true)
      authorize_if expr(kinks_visibility == :everyone)
      authorize_if expr(kinks_visibility == :matches and matched)
    end

    field_policy [:vrchat, :discord, :facetime] do
      description "the owner, matches and moderators"
      authorize_if expr(user_id == ^actor(:id))
      authorize_if expr(matched)
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end
  end

  rate_limit do
    backend(Flirtual.RateLimiter)
  end

  actions do
    defaults [:read]

    create :create do
      primary? true
      description "A new account's empty profile, with its preferences."
      argument :preferences, :map, default: %{}
      change manage_relationship(:preferences, type: :create)
      change Changes.DefaultSlug
    end

    read :by_user do
      argument :user_id, LegacyShortUUID, allow_nil?: false
      get? true
      filter expr(user_id == ^arg(:user_id))
    end

    read :by_reference do
      description "The profile an id or slug names."
      argument :profile_id, Flirtual.Profiles.ProfileReference, allow_nil?: false
      get? true

      prepare {Flirtual.Accounts.Preparations.FilterByReference,
               argument: :profile_id, field: :user_id}
    end

    update :update do
      description "Change what the profile says about its owner."
      require_atomic? false

      accept [
        :slug,
        :display_name,
        :biography,
        :new,
        :domsub,
        :monopoly,
        :country,
        :relationship_types,
        :languages,
        :custom_interests,
        :genders,
        :sexualities,
        :interests,
        :games,
        :platforms,
        :kinks,
        :discord,
        :facetime,
        :playlist
      ]

      argument :timezone, :string do
        description "An IANA time zone; null clears it."
      end

      argument :vrchat, :string do
        description "A VRChat profile link, user id or name; empty clears it."
        constraints allow_empty?: true
      end

      argument :required, {:array, :atom} do
        description "Fields the form requires, which must have a value afterwards."
        default []
        constraints items: [one_of: @requirable]
      end

      validate Validations.Slug
      validate string_length(:display_name, min: 1, max: 32)
      validate {Validations.RichText, field: :biography, min: 48, max: 10_000}
      validate one_of(:country, Data.Country.ids())
      validate {Validations.Count, field: :languages, max: 5}
      validate {Validations.Count, field: :genders, min: 1, max: 4}
      validate Validations.Genders
      validate {Validations.Count, field: :sexualities, max: 3}
      validate {Validations.Count, field: :kinks, max: 8}
      validate {Validations.Count, field: :games, min: 1, max: 5}
      validate {Validations.Count, field: :platforms, min: 1, max: 8}
      validate Validations.Interests
      validate Validations.Playlist
      validate one_of(:timezone, TzExtra.time_zone_ids(include_aliases: true))

      change Changes.SetTimezone
      change Changes.ResolveVRChat
      change Changes.IgnoreDisabled
      validate Flirtual.Validations.Required
      change Flirtual.Changes.RecomputeVisibility
      change Changes.FlagProfileChanges
      change Changes.FlagSlug

      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :user_id]
      emit Flirtual.Profiles.Signals, :matching_changed, fields: [user_id: :user_id]
    end

    action :personality, :struct do
      description "The owner's answers to the personality questions."
      constraints fields: Enum.map(@questions, &{&1, [type: :boolean]})

      argument :profile_id, LegacyShortUUID, allow_nil?: false

      run fn input, _context ->
        with {:ok, profile} <-
               Flirtual.Profiles.get_profile(input.arguments.profile_id, authorize?: false),
             do: {:ok, Map.take(profile, @questions)}
      end
    end

    action :set_personality, :struct do
      description "Answer the personality questions, and answer with every answer."
      constraints fields: Enum.map(@questions, &{&1, [type: :boolean]})

      argument :profile_id, LegacyShortUUID, allow_nil?: false

      for question <- @questions do
        argument question, :boolean
      end

      run fn input, context ->
        answers = Map.take(input.arguments, @questions)

        with {:ok, profile} <-
               Flirtual.Profiles.get_profile(input.arguments.profile_id, authorize?: false),
             {:ok, profile} <-
               Flirtual.Profiles.update_personality(
                 profile,
                 answers,
                 Ash.Context.to_opts(context)
               ),
             do: {:ok, Map.take(profile, @questions)}
      end
    end

    update :update_personality do
      description "Answer the personality questions, which score the profile's traits."
      require_atomic? false
      accept @questions

      validate Validations.PersonalityEnabled
      change Changes.ScorePersonality

      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :user_id]
      emit Flirtual.Profiles.Signals, :matching_changed, fields: [user_id: :user_id]
    end

    update :update_colors do
      description "Set the profile's two gradient colours, a premium feature."
      require_atomic? false
      accept [:color_1, :color_2]

      validate present([:color_1, :color_2])
      validate match(:color_1, ~r/^#[0-9a-f]{6}$/i)
      validate match(:color_2, ~r/^#[0-9a-f]{6}$/i)
      change Changes.NormalizeColors
    end

    update :reset_premium_settings do
      description "Return the Premium-only settings to their defaults, as when Premium ends."
      require_atomic? false
      change set_attribute(:color_1, nil)
      change set_attribute(:color_2, nil)
      change Changes.ResetPremiumWeights

      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :user_id]
      emit Flirtual.Profiles.Signals, :matching_changed, fields: [user_id: :user_id]
    end

    update :clear_discord do
      description "Forget the Discord username typed in by hand, once Discord is linked."
      change set_attribute(:discord, nil)
    end

    update :update_geolocation do
      description "Set the profile's location, stored 5 to 15 km away; null coordinates clear it."
      require_atomic? false

      argument :longitude, :float, constraints: [min: -180, max: 180]
      argument :latitude, :float, constraints: [min: -90, max: 90]

      # Clearing a location is never limited; setting one is, three times a week.
      change {AshRateLimiter.Change,
              action: :update_geolocation,
              limit: 3,
              per: :timer.hours(24 * 7),
              key: &Flirtual.RateLimiter.per_actor/2},
             where: [
               argument_does_not_equal(:longitude, nil),
               argument_does_not_equal(:latitude, nil)
             ]

      change Changes.ObscureGeolocation

      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :user_id]
      emit Flirtual.Profiles.Signals, :matching_changed, fields: [user_id: :user_id]
    end

    update :update_prompts do
      description "Replace the profile's prompt answers, in order."
      require_atomic? false

      argument :prompts, {:array, :map} do
        allow_nil? false

        constraints items: [
                      fields: [
                        prompt: [type: :string, allow_nil?: false],
                        response: [
                          type: :string,
                          allow_nil?: false,
                          constraints: [min_length: 1, max_length: 1500]
                        ]
                      ]
                    ]
      end

      validate {Validations.Count, field: :prompts, max: 5}
      change Changes.ReplacePrompts
    end

    update :update_custom_weights do
      description "Set how much each matchmaking factor counts; all but location need premium."
      require_atomic? false

      argument :custom_weights, :map do
        allow_nil? false

        constraints fields:
                      Enum.map(CustomWeights.weights(), &{&1, [type: :float, allow_nil?: true]})
      end

      change manage_relationship(:custom_weights,
               on_match: :update,
               on_no_match: :create,
               on_missing: :ignore
             )

      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :user_id]
      emit Flirtual.Profiles.Signals, :matching_changed, fields: [user_id: :user_id]
    end

    update :update_advanced_filters do
      description "Replace the profile's advanced filters in every category that's turned on."
      require_atomic? false

      argument :advanced_filters, {:array, :map} do
        allow_nil? false

        constraints items: [
                      fields: [
                        kind: [
                          type: :atom,
                          allow_nil?: false,
                          constraints: [one_of: [:include, :exclude]]
                        ],
                        category: [
                          type: :atom,
                          allow_nil?: false,
                          constraints: [one_of: Flirtual.Profiles.AdvancedFilter.categories()]
                        ],
                        value: [type: :string, allow_nil?: false]
                      ]
                    ]
      end

      change Changes.ReplaceAdvancedFilters

      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :user_id]
      emit Flirtual.Profiles.Signals, :filters_changed, fields: [user_id: :user_id]
    end

    action :matching_changed do
      description """
      Tells matchmaking that something it scores by changed outside a profile write: a birthday,
      or a moderator showing someone again. Called by whoever made the change, without
      authorization.
      """

      argument :user_id, LegacyShortUUID, allow_nil?: false
      emit Flirtual.Profiles.Signals, :matching_changed
      run fn _input, _context -> :ok end
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if accessing_from(User, :profile)
      authorize_if can_read(:user)
      authorize_if signal_in(Flirtual.Billing.Signals, :premium_ended)
    end

    policy action(:reset_premium_settings) do
      authorize_if signal_in(Flirtual.Billing.Signals, :premium_ended)
    end

    policy action([
             :update,
             :update_personality,
             :update_geolocation,
             :update_prompts,
             :update_custom_weights,
             :update_advanced_filters
           ]) do
      description "the profile's owner"
      authorize_if expr(user_id == ^actor(:id))
    end

    policy action([:personality, :set_personality]) do
      description "the profile's owner"
      authorize_if {Flirtual.Checks.ActorReferenced, argument: :profile_id}
    end

    policy action(:update_colors) do
      description "the profile's owner, with premium"
      forbid_unless Checks.ActorPremium
      authorize_if expr(user_id == ^actor(:id))
    end

    policy action([:create, :clear_discord, :matching_changed]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :slug, :string,
      public?: true,
      description: "The profile's handle in its link; never 22 characters, so never an id."

    attribute :display_name, :string, public?: true
    attribute :biography, :string, public?: true
    attribute :new, :boolean, public?: true

    attribute :domsub, :atom,
      constraints: [one_of: [:dominant, :submissive, :switch]],
      public?: true

    attribute :monopoly, :atom,
      constraints: [one_of: [:monogamous, :nonmonogamous]],
      public?: true

    attribute :country, :string, public?: true

    # `relationships` is a name Ash reserves.
    attribute :relationship_types, Entries,
      constraints: [of: Data.Relationship],
      source: :relationships,
      allow_nil?: false,
      default: [],
      public?: true

    attribute :languages, Entries,
      constraints: [of: Data.Language],
      allow_nil?: false,
      default: [],
      public?: true

    attribute :custom_interests, {:array, :string}, allow_nil?: false, default: [], public?: true

    attribute :genders, Entries,
      constraints: [of: Data.Gender],
      allow_nil?: false,
      default: [],
      public?: true

    attribute :sexualities, Entries,
      constraints: [of: Data.Sexuality],
      allow_nil?: false,
      default: [],
      public?: true

    attribute :interests, Entries,
      constraints: [of: Data.Interest],
      allow_nil?: false,
      default: [],
      public?: true

    attribute :games, Entries,
      constraints: [of: Data.Game],
      allow_nil?: false,
      default: [],
      public?: true

    attribute :platforms, Entries,
      constraints: [of: Data.Platform],
      allow_nil?: false,
      default: [],
      public?: true

    attribute :kinks, Entries,
      constraints: [of: Data.Kink],
      allow_nil?: false,
      default: [],
      public?: true

    attribute :openness_score, :integer, source: :openness
    attribute :conscientiousness_score, :integer, source: :conscientiousness
    attribute :agreeableness_score, :integer, source: :agreeableness
    attribute :stored_timezone, :string, source: :timezone

    attribute :longitude, :float, public?: true
    attribute :latitude, :float, public?: true

    for field <- [:vrchat, :vrchat_name, :discord, :facetime, :playlist, :color_1, :color_2] do
      attribute field, :string, public?: true
    end

    update_timestamp :updated_at, type: :utc_datetime, public?: true

    # Answers to the personality questions, which the scores above are computed from. Only
    # their owner reads them, with `:personality`.
    for question <- @questions do
      attribute question, :boolean
    end
  end

  relationships do
    belongs_to :user, User do
      attribute_type LegacyShortUUID
      primary_key? true
      allow_nil? false
      public? true
    end

    has_one :account_preferences, Preferences do
      source_attribute :user_id
      destination_attribute :user_id
    end

    has_one :preferences, ProfilePreferences do
      source_attribute :user_id
      destination_attribute :profile_id
      public? true
    end

    has_one :custom_weights, CustomWeights do
      source_attribute :user_id
      destination_attribute :profile_id
      public? true
    end

    has_many :advanced_filters, AdvancedFilter do
      source_attribute :user_id
      destination_attribute :profile_id
      public? true
    end

    has_many :images, Image do
      source_attribute :user_id
      destination_attribute :profile_id
      sort order: :asc
      public? true
    end

    has_many :prompts, Prompt do
      source_attribute :user_id
      destination_attribute :profile_id
      sort order: :asc
      public? true
    end

    has_one :privacy, Privacy do
      source_attribute :user_id
      destination_attribute :preferences_id
    end

    has_many :likes_sent, LikesAndPasses do
      source_attribute :user_id
      destination_attribute :profile_id
    end

    has_many :likes_received, LikesAndPasses do
      source_attribute :user_id
      destination_attribute :target_id
    end
  end

  signals_in do
    from Flirtual.Billing.Signals do
      on :premium_ended, :reset_premium_settings, get_by: [:user_id]
    end
  end

  calculations do
    calculate :matched,
              :boolean,
              expr(
                exists(likes_sent, target_id == ^actor(:id) and type == :like) and
                  exists(likes_received, profile_id == ^actor(:id) and type == :like)
              )

    calculate :nsfw, :boolean, expr(account_preferences.nsfw == true)

    calculate :country_visibility, :atom, expr(privacy.country)
    calculate :personality_visibility, :atom, expr(privacy.personality)
    calculate :sexuality_visibility, :atom, expr(privacy.sexuality)
    calculate :kinks_visibility, :atom, expr(privacy.kinks)

    # Exact to their owner, and only the sign to anyone else, so the answers can't be inferred.
    calculate :openness,
              :integer,
              expr(
                cond do
                  user_id == ^actor(:id) -> openness_score
                  openness_score > 0 -> 1
                  openness_score < 0 -> -1
                  true -> nil
                end
              ),
              public?: true

    calculate :conscientiousness,
              :integer,
              expr(
                cond do
                  user_id == ^actor(:id) -> conscientiousness_score
                  conscientiousness_score > 0 -> 1
                  conscientiousness_score < 0 -> -1
                  true -> nil
                end
              ),
              public?: true

    calculate :agreeableness,
              :integer,
              expr(
                cond do
                  user_id == ^actor(:id) -> agreeableness_score
                  agreeableness_score > 0 -> 1
                  agreeableness_score < 0 -> -1
                  true -> nil
                end
              ),
              public?: true

    calculate :timezone, :string, Flirtual.Profiles.Profile.ResolvedTimezone, public?: true
  end

  identities do
    identity :slug, [:slug]
  end
end
