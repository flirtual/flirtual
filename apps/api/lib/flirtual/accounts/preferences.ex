defmodule Flirtual.Accounts.Preferences do
  @moduledoc "A user's account preferences, readable by them and by moderators."
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshGraphql.Resource, AshJsonApi.Resource, AshRest.Resource]

  alias Flirtual.Accounts.{Checks, EmailNotifications, Entry, Privacy, PushNotifications}

  graphql do
    type :preferences
  end

  json_api do
    type "preferences"
  end

  postgres do
    table "preferences"
    repo Flirtual.Repo
    migrate? false
  end

  actions do
    defaults [:read]
  end

  policies do
    policy action_type(:read) do
      authorize_if {Checks.SelfOrModerator, owner: :user_id}
    end
  end

  attributes do
    attribute :user_id, Flirtual.AshLegacyShortUUID, primary_key?: true, allow_nil?: false
    attribute :nsfw, :boolean, allow_nil?: false, public?: true

    attribute :theme, :atom,
      constraints: [one_of: [:light, :dark, :system]],
      allow_nil?: false,
      public?: true

    attribute :language, Entry, constraints: [of: Flirtual.Data.Locale], public?: true
    attribute :dismissed, {:array, :string}, allow_nil?: false, public?: true
  end

  relationships do
    has_one :email_notifications, EmailNotifications do
      source_attribute :user_id
      destination_attribute :preferences_id
      public? true
    end

    has_one :push_notifications, PushNotifications do
      source_attribute :user_id
      destination_attribute :preferences_id
      public? true
    end

    has_one :privacy, Privacy do
      source_attribute :user_id
      destination_attribute :preferences_id
      public? true
    end
  end
end
