defmodule Flirtual.Profiles.CustomWeights do
  @moduledoc "How much each matchmaking factor counts for a profile, readable by its owner."
  use Ash.Resource,
    domain: Flirtual.Profiles,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  postgres do
    table "profile_custom_weights"
    repo Flirtual.Repo

    migration_defaults location: "1.0",
                       monopoly: "1.0",
                       games: "1.0",
                       default_interests: "1.0",
                       custom_interests: "1.0",
                       personality: "1.0",
                       languages: "1.0",
                       domsub: "1.0",
                       kinks: "1.0",
                       likes: "1.0",
                       relationship_types: "1.0"

    references do
      reference :profile, on_delete: :delete, match_type: :full
    end
  end

  @weights [
    :location,
    :monopoly,
    :games,
    :default_interests,
    :custom_interests,
    :personality,
    :languages,
    :domsub,
    :kinks,
    :likes,
    :relationship_types
  ]

  def weights, do: @weights

  actions do
    defaults [:read]

    create :create do
      primary? true
      accept @weights
      validate {Flirtual.Profiles.Validations.PremiumWeights, fields: @weights -- [:location]}
    end

    update :update do
      primary? true
      require_atomic? false
      accept @weights
      validate {Flirtual.Profiles.Validations.PremiumWeights, fields: @weights -- [:location]}
    end

    update :reset_premium do
      description "Put every Premium-only weight back to its default, as when Premium ends."

      for weight <- @weights -- [:location] do
        change set_attribute(weight, 1.0)
      end
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if expr(profile_id == ^actor(:id))
    end

    policy action([:create, :update]) do
      description "through its profile's `update_custom_weights`"
      authorize_if accessing_from(Flirtual.Profiles.Profile, :custom_weights)
    end

    policy action(:reset_premium) do
      description "only billing, when Premium ends"
      forbid_if always()
    end
  end

  validations do
    for weight <- @weights do
      validate compare(weight, greater_than_or_equal_to: 0, less_than_or_equal_to: 5)
    end
  end

  attributes do
    for field <- @weights -- [:relationship_types] do
      attribute field, :float, default: 1.0, allow_nil?: false, public?: true
    end

    # `relationships` is a name Ash reserves.
    attribute :relationship_types, :float,
      source: :relationships,
      default: 1.0,
      allow_nil?: false,
      public?: true
  end

  relationships do
    belongs_to :profile, Flirtual.Profiles.Profile do
      attribute_type Flirtual.AshLegacyShortUUID
      destination_attribute :user_id
      primary_key? true
      allow_nil? false
    end
  end
end
