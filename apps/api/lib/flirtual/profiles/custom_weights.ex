defmodule Flirtual.Profiles.CustomWeights do
  @moduledoc "How much each matchmaking factor counts for a profile, readable by its owner."
  use Ash.Resource,
    domain: Flirtual.Profiles,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  rest do
    field_names relationship_types: :relationships
  end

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

  actions do
    defaults [:read]
  end

  policies do
    policy action_type(:read) do
      authorize_if expr(profile_id == ^actor(:id))
    end
  end

  attributes do
    for field <- [
          :location,
          :monopoly,
          :games,
          :default_interests,
          :custom_interests,
          :personality,
          :languages,
          :domsub,
          :kinks,
          :likes
        ] do
      attribute field, :float, allow_nil?: false, public?: true
    end

    # `relationships` is a name Ash reserves.
    attribute :relationship_types, :float,
      source: :relationships,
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
