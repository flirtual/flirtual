defmodule Flirtual.Accounts.Entitlement do
  @moduledoc "A purchase or subscription, readable by its user and by moderators."
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshGraphql.Resource, AshRest.Resource]

  alias Flirtual.AshLegacyShortUUID

  graphql do
    type :entitlement
  end

  rest do
    load [:active, :plan]
  end

  postgres do
    table "entitlements"
    repo Flirtual.Repo
    migrate? false
  end

  actions do
    defaults [:read]
  end

  policies do
    policy action_type(:read) do
      authorize_if {Flirtual.Accounts.Checks.SelfOrModerator, owner: :user_id}
    end
  end

  attributes do
    attribute :id, AshLegacyShortUUID, primary_key?: true, allow_nil?: false, public?: true
    attribute :user_id, AshLegacyShortUUID, allow_nil?: false
    attribute :plan_id, :string

    attribute :kind, :atom,
      constraints: [one_of: [:subscription, :one_time, :consumable]],
      public?: true

    attribute :store, :atom,
      constraints: [one_of: [:app_store, :play_store, :chargebee, :stripe, :promotional]],
      public?: true

    attribute :entitled_until, :utc_datetime, public?: true
    attribute :renews, :boolean, public?: true
    attribute :renewal_pending, :boolean, public?: true
    attribute :quantity, :integer, public?: true
    attribute :created_at, :utc_datetime, public?: true
    attribute :updated_at, :utc_datetime, public?: true
  end

  calculations do
    # A consumable has a quantity, not activeness; no end date means a one-time purchase.
    calculate :active,
              :boolean,
              expr(
                cond do
                  kind == :consumable -> false
                  is_nil(entitled_until) -> true
                  true -> entitled_until > now()
                end
              ),
              public?: true

    calculate :plan, :map, Flirtual.Accounts.Entitlement.Plan, public?: true
  end
end
