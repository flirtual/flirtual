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

  rest do
    includes [:email_notifications, :push_notifications, :privacy]
  end

  postgres do
    table "preferences"
    repo Flirtual.Repo

    migration_types theme: :citext,
                    language: {:varchar, 255},
                    dismissed: {:array, {:varchar, 255}}

    references do
      reference :user, on_delete: :delete, match_type: :full
    end
  end

  actions do
    defaults [:read]

    create :create do
      primary? true
      description "A new account's preferences, with its notification and privacy settings."
      argument :email_notifications, :map, default: %{}
      argument :push_notifications, :map, default: %{}
      argument :privacy, :map, default: %{}

      change manage_relationship(:email_notifications, type: :create)
      change manage_relationship(:push_notifications, type: :create)
      change manage_relationship(:privacy, type: :create)
    end

    update :update do
      accept [:nsfw, :theme, :language]
      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :user_id]
      emit Flirtual.Profiles.Signals, :matching_changed, fields: [user_id: :user_id]
    end

    update :dismiss_notice do
      description "Marks a notice dismissed, once however often it is sent."
      argument :key, :string, allow_nil?: false, constraints: [max_length: 255]

      change atomic_update(
               :dismissed,
               expr(
                 fragment(
                   "array_append(array_remove(?, ?), ?)",
                   dismissed,
                   ^arg(:key),
                   ^arg(:key)
                 )
               ),
               cast_atomic?: false
             )
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if {Checks.SelfOrModerator, owner: :user_id}
    end

    policy action_type(:update) do
      forbid_if expr(not is_nil(^actor(:banned_at)))
      authorize_if expr(user_id == ^actor(:id))
    end

    policy action([:create]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :nsfw, :boolean, public?: true

    attribute :theme, :atom,
      constraints: [one_of: [:light, :dark, :system]],
      allow_nil?: false,
      default: :system,
      public?: true

    attribute :language, Entry, constraints: [of: Flirtual.Data.Locale], public?: true
    attribute :dismissed, {:array, :string}, allow_nil?: false, default: [], public?: true
  end

  relationships do
    belongs_to :user, User,
      attribute_type: AshLegacyShortUUID,
      attribute_public?: true,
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
