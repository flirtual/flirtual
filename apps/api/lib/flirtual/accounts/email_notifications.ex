defmodule Flirtual.Accounts.EmailNotifications do
  @moduledoc "Which email notifications a user gets, readable by them and by moderators."
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  postgres do
    table "preferences_email_notifications"
    repo Flirtual.Repo

    migration_defaults matches: "true",
                       messages: "true",
                       likes: "true",
                       reminders: "true",
                       newsletter: "true"

    references do
      reference :preferences, on_delete: :delete, match_type: :full
    end
  end

  actions do
    defaults [:read]

    update :update do
      accept [:matches, :messages, :likes, :reminders, :newsletter]

      change {Flirtual.Accounts.Changes.SyncUser,
              user_id: :preferences_id, to: [:listmonk, :talkjs]}
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if {Flirtual.Checks.SelfOrModerator, owner: :preferences_id}
    end

    policy action_type(:update) do
      forbid_if expr(not is_nil(^actor(:banned_at)))
      authorize_if expr(preferences_id == ^actor(:id))
    end
  end

  attributes do
    for field <- [:matches, :messages, :likes, :reminders, :newsletter] do
      attribute field, :boolean, allow_nil?: false, public?: true
    end
  end

  relationships do
    belongs_to :preferences, Flirtual.Accounts.Preferences do
      attribute_type Flirtual.AshLegacyShortUUID
      destination_attribute :user_id
      attribute_public? true
      primary_key? true
      allow_nil? false
    end
  end
end
