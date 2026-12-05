defmodule Flirtual.Accounts.AdvancedFilter do
  @moduledoc "One include or exclude filter on a profile's matches, readable by its owner."
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshGraphql.Resource, AshRest.Resource]

  graphql do
    type :advanced_filter
  end

  postgres do
    table "profile_advanced_filters"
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
    # The table has no primary key; a filter is unique by all of its columns.
    attribute :profile_id, Flirtual.Accounts.ShortUUID, primary_key?: true, allow_nil?: false

    attribute :kind, :atom,
      constraints: [one_of: [:include, :exclude]],
      primary_key?: true,
      allow_nil?: false,
      public?: true

    # `Flirtual.User.Profile.AdvancedFilter` owns the categories; it never shrinks them.
    attribute :category, :atom, primary_key?: true, allow_nil?: false, public?: true
    attribute :value, :string, primary_key?: true, allow_nil?: false, public?: true
    attribute :created_at, :utc_datetime
  end
end
