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
    defaults [:read, :destroy]

    create :create do
      description "Run by its profile's `update_advanced_filters`, which authorizes it."
      accept [:profile_id, :kind, :category, :value]
      change Flirtual.Profiles.Changes.AdvancedFilterValue
      change set_attribute(:created_at, &DateTime.utc_now/0)
      validate Flirtual.Profiles.Validations.AdvancedFilter
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if expr(profile_id == ^actor(:id))
    end
  end

  attributes do
    attribute :profile_id, Flirtual.AshLegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      public?: true

    attribute :kind, :atom,
      constraints: [one_of: [:include, :exclude]],
      primary_key?: true,
      allow_nil?: false,
      public?: true

    attribute :category, :atom,
      constraints: [one_of: Flirtual.User.Profile.AdvancedFilter.categories()],
      primary_key?: true,
      allow_nil?: false,
      public?: true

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
