defmodule Flirtual.Billing.Entitlement do
  @moduledoc "A purchase or subscription, readable by its user and by moderators."
  use Ash.Resource,
    domain: Flirtual.Billing,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.AshLegacyShortUUID

  rest do
    load [:active, :plan]
  end

  postgres do
    table "entitlements"
    repo Flirtual.Repo

    migration_types kind: {:varchar, 255},
                    store: {:varchar, 255},
                    store_id: {:varchar, 255},
                    quantity: :integer

    references do
      # The table was once `subscriptions`.
      reference :user, on_delete: :delete, match_type: :full, name: "subscriptions_user_id_fkey"
    end

    custom_indexes do
      index [:entitled_until]
      index [:store_id]
    end
  end

  actions do
    defaults [:read]
  end

  policies do
    policy action_type(:read) do
      authorize_if {Flirtual.Checks.SelfOrModerator, owner: :user_id}
    end
  end

  attributes do
    attribute :id, AshLegacyShortUUID, primary_key?: true, allow_nil?: false, public?: true
    attribute :plan_id, :string, allow_nil?: false

    attribute :kind, :atom,
      constraints: [one_of: [:subscription, :one_time, :consumable]],
      allow_nil?: false,
      public?: true

    attribute :store, :atom,
      constraints: [one_of: [:app_store, :play_store, :chargebee, :stripe, :promotional]],
      allow_nil?: false,
      public?: true

    attribute :entitled_until, :utc_datetime, public?: true
    attribute :renews, :boolean, public?: true
    attribute :renewal_pending, :boolean, public?: true
    attribute :quantity, :integer, public?: true
    attribute :store_id, :string
    attribute :reconciled_at, :utc_datetime
    attribute :created_at, :utc_datetime, allow_nil?: false, public?: true
    attribute :updated_at, :utc_datetime, allow_nil?: false, public?: true
  end

  relationships do
    belongs_to :user, Flirtual.Accounts.User,
      attribute_type: AshLegacyShortUUID,
      allow_nil?: false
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

    calculate :plan, :map, Flirtual.Billing.Entitlement.Plan, public?: true
  end

  identities do
    identity :user_id_store_kind, [:user_id, :store, :kind]
  end
end
