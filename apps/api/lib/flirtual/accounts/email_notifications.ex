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

    references do
      reference :preferences, on_delete: :delete, match_type: :full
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

      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :preferences_id]
    end

    action :unsubscribe do
      description """
      Turns off every email for whoever a marketing email's unsubscribe link was sent to. The
      link's token is all it takes: nobody signs in to follow it.
      """

      argument :token, :uuid, allow_nil?: false, sensitive?: true

      run Flirtual.Accounts.Actions.Unsubscribe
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

    policy action(:unsubscribe) do
      description "anyone: the link's token is what they act on"
      authorize_if always()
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
      attribute_type Flirtual.AshLegacyShortUUID
      destination_attribute :user_id
      attribute_public? true
      primary_key? true
      allow_nil? false
    end
  end
end
