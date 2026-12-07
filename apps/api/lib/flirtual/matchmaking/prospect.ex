defmodule Flirtual.Matchmaking.Prospect do
  @moduledoc """
  Someone in a person's queue, at a position; completed once answered. `fallback` marks people
  found only after the filters were relaxed, who always come after the rest.
  """
  use Ash.Resource,
    domain: Flirtual.Matchmaking,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.AshLegacyShortUUID
  alias Flirtual.Matchmaking.Prospect

  postgres do
    table "prospects"
    repo Flirtual.Repo
    migration_types kind: :citext, position: :integer, completed_at: :utc_datetime_usec
    migration_defaults score: "0.0", fallback: "false", created_at: "nil"

    references do
      reference :profile, on_delete: :delete, match_type: :full
      reference :target, on_delete: :delete, match_type: :full, index?: true
    end

    custom_indexes do
      index [:profile_id, :kind, :completed_at],
        name: "prospects_completed_at_index",
        where: "completed_at IS NOT NULL"

      index [:profile_id, :kind, :position],
        name: "prospects_uncompleted_position_index",
        where: "completed_at IS NULL"
    end
  end

  actions do
    defaults [:read, :destroy]

    read :uncompleted do
      argument :profile_id, AshLegacyShortUUID, allow_nil?: false
      argument :kind, Flirtual.Matchmaking.Kind, allow_nil?: false

      filter expr(
               profile_id == ^arg(:profile_id) and kind == ^arg(:kind) and is_nil(completed_at)
             )

      prepare build(sort: [position: :asc, target_id: :asc])
    end

    read :last_completed do
      argument :profile_id, AshLegacyShortUUID, allow_nil?: false
      argument :kind, Flirtual.Matchmaking.Kind, allow_nil?: false
      get? true

      filter expr(
               profile_id == ^arg(:profile_id) and kind == ^arg(:kind) and
                 not is_nil(completed_at)
             )

      prepare build(sort: [completed_at: :desc], limit: 1)
    end

    create :enqueue do
      description "Puts someone in a queue at a position, or moves them there if they're in it."
      accept [:profile_id, :target_id, :kind, :position, :score, :fallback, :completed_at]
      upsert? true
      upsert_identity :profile_id_target_id_kind
      upsert_fields [:position, :score, :fallback]
    end

    update :complete do
      accept [:completed_at]
    end

    update :restore do
      description "Puts an answered prospect back at the head of its queue, for an undo."
      accept [:position]
      change set_attribute(:completed_at, nil)
    end

    action :skip do
      description "Drops someone from the actor's queues once they can no longer be seen."
      argument :target_id, AshLegacyShortUUID, allow_nil?: false
      run Prospect.Skip
    end

    read :of_hidden_users do
      description "Prospects of people who are no longer visible."
      filter expr(target.user.status != :visible)
    end
  end

  policies do
    # Its own jobs: the compute trigger and signal listeners.
    bypass AshOban.Checks.AshObanInteraction do
      authorize_if always()
    end

    policy action(:skip) do
      forbid_unless Flirtual.Checks.ActorActive
      authorize_if Flirtual.Checks.ActorAcknowledged
    end

    policy action([
             :destroy,
             :read,
             :uncompleted,
             :last_completed,
             :enqueue,
             :complete,
             :restore,
             :of_hidden_users
           ]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :id, AshLegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      default: &Flirtual.LegacyShortUUID.generate/0

    attribute :kind, Flirtual.Matchmaking.Kind, allow_nil?: false
    attribute :position, :integer, allow_nil?: false
    attribute :score, :float, allow_nil?: false, default: 0.0
    attribute :fallback, :boolean, allow_nil?: false, default: false
    attribute :completed_at, :utc_datetime_usec
    attribute :created_at, :utc_datetime, allow_nil?: false, default: &DateTime.utc_now/0
  end

  relationships do
    belongs_to :profile, Flirtual.Profiles.Profile do
      attribute_type AshLegacyShortUUID
      destination_attribute :user_id
      allow_nil? false
    end

    belongs_to :target, Flirtual.Profiles.Profile do
      attribute_type AshLegacyShortUUID
      destination_attribute :user_id
      allow_nil? false
    end
  end

  signals_in do
    from Flirtual.Accounts.Signals do
      on :user_changed, :forget_hidden,
        action: :destroy,
        read_action: :of_hidden_users,
        get_by: [target_id: :user_id],
        delivery: {AshOban.Signals, queue: :default}
    end
  end

  identities do
    identity :profile_id_target_id_kind, [:profile_id, :target_id, :kind]
  end
end
