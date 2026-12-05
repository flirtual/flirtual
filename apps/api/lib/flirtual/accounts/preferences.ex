defmodule Flirtual.Accounts.Preferences do
  @moduledoc "A user's account preferences, readable by them and by moderators."
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.Accounts.{EmailNotifications, Privacy, PushNotifications, User}
  alias Flirtual.AshLegacyShortUUID
  alias Flirtual.Checks
  alias Flirtual.Types.Entry

  postgres do
    table "preferences"
    repo Flirtual.Repo

    migration_types theme: :citext,
                    language: {:varchar, 255},
                    dismissed: {:array, {:varchar, 255}}

    migration_defaults theme: ~S("system"), dismissed: "[]"

    references do
      reference :user, on_delete: :delete, match_type: :full
    end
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
    attribute :nsfw, :boolean, public?: true

    attribute :theme, :atom,
      constraints: [one_of: [:light, :dark, :system]],
      allow_nil?: false,
      public?: true

    attribute :language, Entry, constraints: [of: Flirtual.Data.Locale], public?: true
    attribute :dismissed, {:array, :string}, allow_nil?: false, public?: true
  end

  relationships do
    belongs_to :user, User,
      attribute_type: AshLegacyShortUUID,
      primary_key?: true,
      allow_nil?: false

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
