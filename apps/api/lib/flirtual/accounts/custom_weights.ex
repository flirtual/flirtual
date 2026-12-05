defmodule Flirtual.Accounts.CustomWeights do
  @moduledoc "How much each matchmaking factor counts for a profile, readable by its owner."
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshGraphql.Resource, AshRest.Resource]

  graphql do
    type :custom_weights
  end

  rest do
    field_names relationship_types: :relationships
  end

  postgres do
    table "profile_custom_weights"
    repo Flirtual.Repo
    migrate? false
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
    attribute :profile_id, Flirtual.Accounts.ShortUUID, primary_key?: true, allow_nil?: false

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
end
