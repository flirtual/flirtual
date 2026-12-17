defmodule Flirtual.Accounts.PushNotifications do
  @moduledoc """
  Which push notifications a user gets, readable by them and by moderators. While TalkJS sends
  message notifications, it holds the user's push tokens only while `messages` is on.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource, AshOban]

  import AshOban.Changes.BuiltinChanges

  postgres do
    table "preferences_push_notifications"
    repo Flirtual.Repo

    references do
      reference :preferences, on_delete: :delete, match_type: :full
    end
  end

  oban do
    triggers do
      trigger :sync_talkjs do
        action :sync_talkjs
        scheduler_cron false
        queue :default
        max_attempts 3
        worker_module_name Flirtual.Accounts.PushNotifications.AshOban.Worker.SyncToTalkjs
        scheduler_module_name Flirtual.Accounts.PushNotifications.AshOban.Scheduler.SyncToTalkjs
      end
    end
  end

  actions do
    defaults [:read]

    create :create do
      primary? true
      accept [:newsletter]
    end

    update :update do
      accept [:matches, :messages, :likes, :reminders, :newsletter]
      # Whether `messages` changes is known only once the row is read.
      require_atomic? false
      change run_oban_trigger(:sync_talkjs), where: changing(:messages)
    end

    update :sync_talkjs do
      description "Gives TalkJS the user's push tokens while `messages` is on, and takes them back when it's off."
      require_atomic? false
      change Flirtual.Accounts.Changes.SyncPushTokens
    end
  end

  policies do
    # Its own jobs: the `:sync_talkjs` trigger.
    bypass AshOban.Checks.AshObanInteraction do
      authorize_if always()
    end

    policy action_type(:read) do
      authorize_if {Flirtual.Checks.SelfOrModerator, owner: :preferences_id}
    end

    policy action_type(:update) do
      forbid_if expr(not is_nil(^actor(:banned_at)))
      authorize_if expr(preferences_id == ^actor(:id))
    end

    policy action([:create]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    for field <- [:matches, :messages, :likes, :reminders, :newsletter] do
      attribute field, :boolean, allow_nil?: false, default: true, public?: true
    end
  end

  relationships do
    belongs_to :preferences, Flirtual.Accounts.Preferences do
      attribute_type Flirtual.LegacyShortUUID
      destination_attribute :user_id
      attribute_public? true
      primary_key? true
      allow_nil? false
    end
  end
end
