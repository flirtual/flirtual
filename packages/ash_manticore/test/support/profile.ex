defmodule AshManticore.Test.Profile do
  @moduledoc false
  # The search document `Flirtual.Search` stores today: tags, languages and boosts are hashed
  # into 63-bit integers, dates are Unix seconds, and `id` hashes the user's id in `uid`.

  use Ash.Resource,
    domain: AshManticore.Test.Domain,
    data_layer: AshManticore.DataLayer

  manticore do
    repo(AshManticore.Test.Repo)
    table "ash_manticore_profiles"
  end

  actions do
    defaults [:read, :destroy, create: :*]

    create :upsert do
      accept :*
      upsert? true
    end

    create :replace do
      accept :*
      upsert? true
      upsert_fields :replace_all
    end

    create :upsert_country do
      accept :*
      upsert? true
      upsert_fields [:country]
    end

    update :update do
      primary? true
      accept :*
      require_atomic? false
    end
  end

  attributes do
    integer_primary_key :id, writable?: true, generated?: false, public?: true

    attribute :uid, :string, allow_nil?: false, public?: true, constraints: [trim?: false]

    for name <-
          [:dob, :active_at, :agemin, :agemax, :openness, :conscientiousness] ++
            [:agreeableness, :country, :tz_norm] do
      attribute name, :integer, allow_nil?: false, default: 0, public?: true
    end

    for name <- [:tags, :tags_lf, :languages, :boosts] do
      attribute name, {:array, :integer}, allow_nil?: false, default: [], public?: true
    end

    for name <- [:nsfw, :hidden_from_nonvisible, :has_geo] do
      attribute name, :boolean, allow_nil?: false, default: false, public?: true
    end

    for name <- [:lat, :lon, :like_multiplier] do
      attribute name, :float, allow_nil?: false, default: 0.0, public?: true
    end
  end

  calculations do
    # A slice of matchmaking's weighted score (`Flirtual.Search.compile_factor/2`).
    calculate :score, :float do
      argument :boost, :integer, allow_nil?: false
      argument :boost_weight, :float, default: 0.0
      argument :now, :integer, default: 0
      argument :active_weight, :float, default: 0.0
      argument :random_weight, :float, default: 0.0

      # Activity halves every 14 days (1_209_600 seconds).
      calculation expr(
                    ^arg(:boost_weight) * if(has(boosts, ^arg(:boost)), do: 1.0, else: 0.0) +
                      ^arg(:active_weight) *
                        exp(
                          type(active_at - ^arg(:now), :float) * 0.6931471805599453 / 1_209_600.0
                        ) +
                      ^arg(:random_weight) * rand()
                  )
    end

    # Matchmaking's same-country boost for people without a geolocation of their own.
    calculate :missing_geo_boost, :float do
      argument :boost, :integer, allow_nil?: false

      calculation expr(if(not has_geo and has(boosts, ^arg(:boost)), do: 1.0, else: 0.0))
    end
  end
end
