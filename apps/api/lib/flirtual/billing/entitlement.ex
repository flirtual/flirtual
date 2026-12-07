defmodule Flirtual.Billing.Entitlement do
  @moduledoc """
  A purchase or subscription, one per user, store and kind, readable by its user and by
  moderators. The stores are authoritative: `Flirtual.Billing.Reconciliation` writes what they
  report, and only promotional grants are written here by hand.
  """
  use Ash.Resource,
    domain: Flirtual.Billing,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.AshLegacyShortUUID
  alias Flirtual.Billing.Entitlement.{Changes, Validations}
  alias Flirtual.Data.Plan

  rest do
    load [:active]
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

    read :list_own do
      description "The actor's entitlements, newest first."
      filter expr(user_id == ^actor(:id))
      prepare build(sort: [created_at: :desc])
    end

    read :by_user do
      argument :user_id, AshLegacyShortUUID, allow_nil?: false
      filter expr(user_id == ^arg(:user_id))
    end

    read :by_store_id do
      get? true
      argument :store_id, :string, allow_nil?: false
      filter expr(store_id == ^arg(:store_id))
    end

    create :record_purchase do
      description """
      Records which plan and store a purchase came from, for a purchase the store can't be
      asked about by customer. Only a reconcile decides whether it entitles.
      """

      accept [:user_id, :plan_id, :store, :store_id]
      upsert? true
      upsert_identity :user_id_store_kind
      upsert_fields [:plan_id, :store_id, :updated_at]
      change Changes.SetKind
    end

    create :reconcile_create do
      accept [
        :user_id,
        :plan_id,
        :kind,
        :store,
        :store_id,
        :entitled_until,
        :renews,
        :renewal_pending,
        :reconciled_at
      ]
    end

    update :reconcile_update do
      accept [
        :plan_id,
        :store_id,
        :entitled_until,
        :renews,
        :renewal_pending,
        :reconciled_at
      ]
    end

    create :grant_promotional do
      description "Gives a user promotional Premium until it is revoked."
      accept [:user_id]
      upsert? true
      upsert_identity :user_id_store_kind

      upsert_fields [
        :plan_id,
        :store_id,
        :entitled_until,
        :renews,
        :reconciled_at,
        :updated_at
      ]

      change set_attribute(:plan_id, "promotional")
      change set_attribute(:store, :promotional)
      change set_attribute(:kind, :one_time)
      change set_attribute(:store_id, nil)
      change set_attribute(:entitled_until, nil)
      change set_attribute(:renews, nil)
      change set_attribute(:reconciled_at, nil)
      validate Validations.NoOtherPremium
      emit Flirtual.Billing.Signals, :premium_started, fields: [user_id: :user_id]
    end

    update :revoke_promotional do
      description "Ends a promotional grant now."
      require_atomic? false
      validate Validations.Active
      change set_attribute(:entitled_until, &DateTime.utc_now/0)
      emit Flirtual.Billing.Signals, :premium_ended, fields: [user_id: :user_id]
    end
  end

  policies do
    policy action([:read, :list_own]) do
      authorize_if {Flirtual.Checks.SelfOrModerator, owner: :user_id}
    end

    policy action([:grant_promotional, :revoke_promotional]) do
      authorize_if {Flirtual.Checks.ActorHasTag, tag: :admin}
    end

    policy action([
             :by_user,
             :by_store_id,
             :record_purchase,
             :reconcile_create,
             :reconcile_update
           ]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :id, AshLegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      public?: true,
      writable?: false,
      default: &Ecto.UUID.generate/0

    attribute :plan_id, :string,
      allow_nil?: false,
      public?: true,
      description: "A plan's id from `GET /plans`."

    attribute :kind, :atom,
      constraints: [one_of: [:subscription, :one_time, :consumable]],
      allow_nil?: false,
      public?: true

    attribute :store, :atom,
      constraints: [one_of: [:app_store, :play_store, :chargebee, :stripe, :promotional]],
      allow_nil?: false,
      public?: true

    attribute :entitled_until, :utc_datetime,
      public?: true,
      description: "When it stops entitling; never, for a one-time purchase."

    attribute :renews, :boolean, public?: true
    attribute :renewal_pending, :boolean, public?: true
    attribute :quantity, :integer, public?: true
    attribute :store_id, :string
    attribute :reconciled_at, :utc_datetime

    attribute :created_at, :utc_datetime,
      allow_nil?: false,
      public?: true,
      writable?: false,
      default: &DateTime.utc_now/0

    attribute :updated_at, :utc_datetime,
      allow_nil?: false,
      public?: true,
      writable?: false,
      default: &DateTime.utc_now/0,
      update_default: &DateTime.utc_now/0,
      match_other_defaults?: true
  end

  relationships do
    belongs_to :user, Flirtual.Accounts.User,
      attribute_type: AshLegacyShortUUID,
      allow_nil?: false
  end

  calculations do
    calculate :active,
              :boolean,
              expr(
                cond do
                  kind == :consumable -> false
                  is_nil(entitled_until) -> true
                  true -> entitled_until > now()
                end
              ),
              public?: true,
              description:
                "Whether it entitles now. A consumable has a quantity instead, and never does."
  end

  @doc """
  Whether an entitlement entitles at `now`: the `:active` calculation, for rows already in hand.
  Works on any map with `kind` and `entitled_until`, as a store's reported rows are.
  """
  def active?(entitlement, now \\ DateTime.utc_now())
  def active?(%{kind: :consumable}, _now), do: false
  def active?(%{entitled_until: nil}, _now), do: true
  def active?(%{entitled_until: until}, now), do: DateTime.after?(until, now)

  @doc "Whether any of `entitlements` is an active Premium plan at `now`."
  def premium?(entitlements, now \\ DateTime.utc_now()) when is_list(entitlements),
    do: Enum.any?(entitlements, &(active?(&1, now) and premium_plan?(&1.plan_id)))

  defp premium_plan?(plan_id), do: match?(%Plan{product: "premium"}, Plan.get(plan_id))

  identities do
    identity :user_id_store_kind, [:user_id, :store, :kind]
  end
end
