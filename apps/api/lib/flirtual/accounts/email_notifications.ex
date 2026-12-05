defmodule Flirtual.Accounts.EmailNotifications do
  @moduledoc "Which email notifications a user gets, readable by them and by moderators."
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshGraphql.Resource, AshRest.Resource]

  graphql do
    type :email_notifications
  end

  postgres do
    table "preferences_email_notifications"
    repo Flirtual.Repo
    migrate? false
  end

  actions do
    defaults [:read]
  end

  policies do
    policy action_type(:read) do
      authorize_if {Flirtual.Accounts.Checks.SelfOrModerator, owner: :preferences_id}
    end
  end

  attributes do
    attribute :preferences_id, Flirtual.AshLegacyShortUUID, primary_key?: true, allow_nil?: false

    for field <- [:matches, :messages, :likes, :reminders, :newsletter] do
      attribute field, :boolean, allow_nil?: false, public?: true
    end
  end
end
