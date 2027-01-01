defmodule Flirtual.Matchmaking.Queue do
  @moduledoc """
  One person's queue in one mode: when it was computed, whether it's serving fallback, and
  today's like and pass counts. A queue with no row yet is a fresh one.
  """
  use Ash.Resource,
    domain: Flirtual.Matchmaking,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource, AshOban]

  alias Flirtual.LegacyShortUUID
  alias Flirtual.Matchmaking.Queue

  postgres do
    table "queues"
    repo Flirtual.Repo

    migration_types kind: :citext,
                    computed_at: :utc_datetime_usec,
                    likes_count: :integer,
                    passes_count: :integer

    migration_defaults fallback_active: "false",
                       undone: "false",
                       likes_count: "0",
                       passes_count: "0"

    references do
      reference :profile, on_delete: :delete, match_type: :full
    end
  end

  oban do
    triggers do
      # Run on demand (`Flirtual.Matchmaking.enqueue_compute/2`), never on a schedule.
      trigger :compute do
        action :compute
        queue :matchmaking
        scheduler_cron false
        max_attempts 3
        worker_module_name Flirtual.Matchmaking.Queue.AshOban.Worker.Compute
        scheduler_module_name Flirtual.Matchmaking.Queue.AshOban.Scheduler.Compute
        worker_opts unique: [period: 60, states: :incomplete, keys: [:primary_key]]
      end
    end
  end

  actions do
    defaults [:read]

    create :open do
      description "Makes sure a queue has a row, leaving one that exists as it is."
      accept [:profile_id, :kind]
      upsert? true
      upsert_fields [:kind]
    end

    action :current, Queue.State do
      description "What the actor sees next in a mode, and how many likes and passes are left."
      argument :kind, Flirtual.Matchmaking.Kind, allow_nil?: false
      run Queue.Current
    end

    action :dismiss_notice do
      description "Hides the notice that the queue has run out of people who fit every filter."
      argument :kind, Flirtual.Matchmaking.Kind, allow_nil?: false
      run Queue.DismissNotice
    end

    update :set do
      description "Sets the queue's state, for matchmaking's own bookkeeping."

      accept [
        :computed_at,
        :fallback_active,
        :fallback_notified_at,
        :filters_updated_at,
        :exhausted_at,
        :undone,
        :likes_count,
        :passes_count,
        :reset_at
      ]
    end

    update :reset_daily_counts do
      description "Forgets today's likes and passes, for someone whose Premium just started."
      change set_attribute(:likes_count, 0)
      change set_attribute(:passes_count, 0)
      change set_attribute(:reset_at, nil)
    end

    update :count do
      description "Counts one more like or pass, re-arming undo."
      argument :counter, :atom, allow_nil?: false, constraints: [one_of: [:likes, :passes]]
      change set_attribute(:undone, false)

      change atomic_update(
               :likes_count,
               expr(if(^arg(:counter) == :likes, do: likes_count + 1, else: likes_count))
             )

      change atomic_update(
               :passes_count,
               expr(if(^arg(:counter) == :passes, do: passes_count + 1, else: passes_count))
             )
    end

    update :uncount do
      description "Takes back one like or pass, once, for an undo."
      argument :counter, :atom, allow_nil?: false, constraints: [one_of: [:likes, :passes]]
      change set_attribute(:undone, true)

      change atomic_update(
               :likes_count,
               expr(
                 if(^arg(:counter) == :likes and likes_count > 0,
                   do: likes_count - 1,
                   else: likes_count
                 )
               )
             )

      change atomic_update(
               :passes_count,
               expr(
                 if(^arg(:counter) == :passes and passes_count > 0,
                   do: passes_count - 1,
                   else: passes_count
                 )
               )
             )
    end

    action :refresh do
      description "Prunes and recomputes the queues of people whose filters changed."

      argument :signals, {:array, :struct},
        constraints: [items: [instance_of: Flirtual.Profiles.Signals.FiltersChanged]]

      run fn input, _context ->
        input.arguments.signals
        |> Enum.map(& &1.user_id)
        |> Enum.uniq()
        |> Enum.each(&Flirtual.Matchmaking.refresh_queues(&1, filters_updated: true))
      end
    end

    action :recompute do
      description "Recomputes the queues of people whose prospects would score differently."

      argument :signals, {:array, :struct},
        constraints: [items: [instance_of: Flirtual.Profiles.Signals.MatchingChanged]]

      run fn input, _context ->
        for user_id <- input.arguments.signals |> Enum.map(& &1.user_id) |> Enum.uniq(),
            kind <- Flirtual.Matchmaking.kinds(),
            do: Flirtual.Matchmaking.enqueue_compute(user_id, kind)

        :ok
      end
    end

    update :compute do
      description "Refills the queue from the search index."
      require_atomic? false
      # Searches outside a transaction, then writes in its own.
      transaction? false
      manual Queue.Compute
    end
  end

  policies do
    # Its own jobs: the compute trigger and signal listeners.
    bypass AshOban.Checks.AshObanInteraction do
      authorize_if always()
    end

    policy action([:read, :reset_daily_counts]) do
      authorize_if signal_in(Flirtual.Billing.Signals, :premium_started)
    end

    policy action([:current, :dismiss_notice]) do
      authorize_if Flirtual.Checks.ActorActive
    end

    policy action([:open, :set, :count, :uncount, :refresh, :recompute, :compute]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :profile_id, LegacyShortUUID, primary_key?: true, allow_nil?: false

    attribute :kind, Flirtual.Matchmaking.Kind,
      primary_key?: true,
      allow_nil?: false

    attribute :computed_at, :utc_datetime_usec
    attribute :fallback_active, :boolean, allow_nil?: false, default: false
    attribute :fallback_notified_at, :utc_datetime
    attribute :filters_updated_at, :utc_datetime
    attribute :exhausted_at, :utc_datetime
    attribute :undone, :boolean, allow_nil?: false, default: false
    attribute :likes_count, :integer, allow_nil?: false, default: 0
    attribute :passes_count, :integer, allow_nil?: false, default: 0
    attribute :reset_at, :utc_datetime
  end

  relationships do
    belongs_to :profile, Flirtual.Profiles.Profile do
      source_attribute :profile_id
      destination_attribute :user_id
      define_attribute? false
    end
  end

  signals_in do
    from Flirtual.Billing.Signals do
      on :premium_started, :reset_daily_counts, get_by: [profile_id: :user_id]
    end

    from Flirtual.Profiles.Signals do
      on :filters_changed, :refresh,
        batch?: true,
        delivery: {AshOban.Signals, queue: :default, unique: false}

      on :matching_changed, :recompute,
        batch?: true,
        delivery: {AshOban.Signals, queue: :default, unique: false}
    end
  end
end
