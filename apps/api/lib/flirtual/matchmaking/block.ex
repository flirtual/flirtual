defmodule Flirtual.Matchmaking.Block do
  @moduledoc """
  One person blocking another: neither sees the other again, their answers to each other and
  their places in each other's queues are dropped, and their conversation closes.
  """
  use Ash.Resource,
    domain: Flirtual.Matchmaking,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.LegacyShortUUID
  alias Flirtual.Matchmaking.Block

  postgres do
    table "blocks"
    repo Flirtual.Repo
    migration_defaults created_at: "nil"

    references do
      reference :profile, on_delete: :delete, match_type: :full, index?: true
      reference :target, on_delete: :delete, match_type: :full, index?: true
    end
  end

  actions do
    defaults [:read]

    destroy :destroy_internal do
      description "Removes a block, for `:unblock`."
    end

    create :create do
      description "Blocks someone the actor can see."
      argument :user_id, LegacyShortUUID, allow_nil?: false
      change set_attribute(:profile_id, actor(:id))
      change Block.Create
      emit Flirtual.Matchmaking.Signals, :users_unmatched, fields: [user_id: :profile_id]
    end

    create :create_from_report do
      description "Blocks someone the actor reported, whether or not they can still see them."
      argument :user_id, LegacyShortUUID, allow_nil?: false
      change set_attribute(:profile_id, actor(:id))
      change {Block.Create, check_visible?: false}
      emit Flirtual.Matchmaking.Signals, :users_unmatched, fields: [user_id: :profile_id]
    end

    action :unblock do
      description "Lifts the actor's block on someone."
      argument :user_id, LegacyShortUUID, allow_nil?: false
      run Block.Unblock
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if relates_to_actor_via(:profile)
    end

    policy action([:create, :create_from_report, :unblock]) do
      authorize_if actor_present()
    end

    policy action([:destroy_internal]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :id, LegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      default: &Flirtual.LegacyShortUUID.generate/0

    attribute :created_at, :utc_datetime,
      allow_nil?: false,
      public?: true,
      default: &DateTime.utc_now/0
  end

  relationships do
    belongs_to :profile, Flirtual.Accounts.User,
      attribute_type: LegacyShortUUID,
      allow_nil?: false,
      public?: true,
      attribute_public?: true

    belongs_to :target, Flirtual.Accounts.User,
      attribute_type: LegacyShortUUID,
      allow_nil?: false,
      public?: true,
      attribute_public?: true
  end

  identities do
    identity :profile_id_target_id, [:profile_id, :target_id]
  end
end
