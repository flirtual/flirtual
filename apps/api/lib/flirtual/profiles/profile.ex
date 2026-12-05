defmodule Flirtual.Profiles.Profile do
  @moduledoc """
  A user's profile. Readable wherever its user is; its private fields follow the user's privacy
  settings and whether the viewer is a match.
  """
  use Ash.Resource,
    domain: Flirtual.Profiles,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.Accounts.{Preferences, Privacy, User}
  alias Flirtual.Checks
  alias Flirtual.Matchmaking.LikesAndPasses
  alias Flirtual.Media.Image
  alias Flirtual.Profiles.{AdvancedFilter, CustomWeights, ProfilePreferences, Prompt}
  alias Flirtual.Types.Entries

  alias Flirtual.AshLegacyShortUUID

  alias Flirtual.Data

  rest do
    load [:openness, :conscientiousness, :agreeableness, :timezone]
    includes [:images, :prompts, :preferences, :custom_weights, :advanced_filters]
    field_names relationship_types: :relationships
  end

  postgres do
    table "profiles"
    repo Flirtual.Repo

    migration_types domsub: :citext,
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

    migration_defaults relationship_types: "[]",
                       languages: "[]",
                       custom_interests: "[]",
                       genders: "[]",
                       sexualities: "[]",
                       interests: "[]",
                       games: "[]",
                       platforms: "[]",
                       kinks: "[]"

    references do
      reference :user, on_delete: :delete
    end
  end

  field_policies do
    field_policy [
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

  actions do
    defaults [:read]

    read :by_user do
      argument :user_id, AshLegacyShortUUID, allow_nil?: false
      get? true
      filter expr(user_id == ^arg(:user_id))
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if accessing_from(User, :profile)
      authorize_if can_read(:user)
    end
  end

  attributes do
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
      public?: true

    attribute :languages, Entries,
      constraints: [of: Data.Language],
      allow_nil?: false,
      public?: true

    attribute :custom_interests, {:array, :string}, allow_nil?: false, public?: true
    attribute :genders, Entries, constraints: [of: Data.Gender], allow_nil?: false, public?: true

    attribute :sexualities, Entries,
      constraints: [of: Data.Sexuality],
      allow_nil?: false,
      public?: true

    attribute :interests, Entries,
      constraints: [of: Data.Interest],
      allow_nil?: false,
      public?: true

    attribute :games, Entries, constraints: [of: Data.Game], allow_nil?: false, public?: true

    attribute :platforms, Entries,
      constraints: [of: Data.Platform],
      allow_nil?: false,
      public?: true

    attribute :kinks, Entries, constraints: [of: Data.Kink], allow_nil?: false, public?: true

    attribute :openness_score, :integer, source: :openness
    attribute :conscientiousness_score, :integer, source: :conscientiousness
    attribute :agreeableness_score, :integer, source: :agreeableness
    attribute :stored_timezone, :string, source: :timezone

    attribute :longitude, :float, public?: true
    attribute :latitude, :float, public?: true

    for field <- [:vrchat, :vrchat_name, :discord, :facetime, :playlist, :color_1, :color_2] do
      attribute field, :string, public?: true
    end

    attribute :updated_at, :utc_datetime, allow_nil?: false, public?: true

    # Answers to the personality questions, which the scores above are computed from.
    for index <- 0..8 do
      attribute :"question#{index}", :boolean
    end
  end

  relationships do
    belongs_to :user, User do
      attribute_type AshLegacyShortUUID
      primary_key? true
      allow_nil? false
      attribute_public? false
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
end
