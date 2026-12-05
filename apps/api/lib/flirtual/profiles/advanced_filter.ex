defmodule Flirtual.Profiles.AdvancedFilter do
  @moduledoc "One include or exclude filter on a profile's matches, readable by its owner."
  use Ash.Resource,
    domain: Flirtual.Profiles,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  postgres do
    table "profile_advanced_filters"
    repo Flirtual.Repo
    migration_types kind: :citext, category: :citext

    references do
      reference :profile, on_delete: :delete, match_type: :full, index?: true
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
    attribute :profile_id, Flirtual.AshLegacyShortUUID, primary_key?: true, allow_nil?: false

    attribute :kind, :atom,
      constraints: [one_of: [:include, :exclude]],
      primary_key?: true,
      allow_nil?: false,
      public?: true

    # `Flirtual.User.Profile.AdvancedFilter` owns the categories; it never shrinks them.
    attribute :category, :atom, primary_key?: true, allow_nil?: false, public?: true
    attribute :value, :string, primary_key?: true, allow_nil?: false, public?: true
    attribute :created_at, :utc_datetime, allow_nil?: false
  end

  relationships do
    belongs_to :profile, Flirtual.Profiles.Profile do
      destination_attribute :user_id
      define_attribute? false
    end
  end
end
