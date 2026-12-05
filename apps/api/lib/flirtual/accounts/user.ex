defmodule Flirtual.Accounts.User do
  @moduledoc """
  A user as other users and moderators see them. Who may read a user is the read policy; which
  of their fields each viewer gets is a field policy, decided in the same query.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshGraphql.Resource, AshJsonApi.Resource, AshRest.Resource]

  alias Flirtual.Accounts.{
    Block,
    Checks,
    Connection,
    Entitlement,
    LikesAndPasses,
    Passkey,
    Preferences,
    Profile
  }

  alias Flirtual.AshLegacyShortUUID

  alias Flirtual.Accounts.User.Computed

  graphql do
    type :user
  end

  json_api do
    type "user"
    includes profile: [:images], preferences: [], connections: []
  end

  field_policies do
    field_policy [:slug, :status, :tags, :age, :active_at, :talkjs_id] do
      authorize_if always()
    end

    field_policy [
      :talkjs_signature,
      :apns_tokens,
      :fcm_tokens,
      :push_count,
      :rating_prompts,
      :news,
      :updated_at,
      :talkjs_token,
      :has_password,
      :ban
    ] do
      description "the user"
      authorize_if expr(id == ^actor(:id))
    end

    field_policy [
      :email,
      :phone_number,
      :phone_confirmed_at,
      :moderator_message,
      :deactivated_at,
      :email_confirmed_at,
      :created_at,
      :tns_discord_in_biography,
      :platforms,
      :born_at
    ] do
      description "the user and moderators"
      authorize_if {Checks.SelfOrModerator, owner: :id}
    end

    field_policy [
      :moderator_note,
      :auto_shadowbanned_at,
      :indef_shadowbanned_at,
      :warn_shadowbanned_at,
      :payments_banned_at,
      :banned_at,
      :age_verifications,
      :last_login_method,
      :match_count,
      :blocked_by_count
    ] do
      description "moderators"
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end

    field_policy :login_locations do
      description "moderators and admins"
      authorize_if {Checks.ActorHasTag, tag: :moderator}
      authorize_if {Checks.ActorHasTag, tag: :admin}
    end

    field_policy :revenuecat_id do
      description "the user and admins"
      authorize_if expr(id == ^actor(:id))
      authorize_if {Checks.ActorHasTag, tag: :admin}
    end

    field_policy [:previous_email, :chargebee_id, :stripe_id] do
      description "admins"
      authorize_if {Checks.ActorHasTag, tag: :admin}
    end
  end

  rest do
    load [
      :has_password,
      :age,
      :active_at,
      :talkjs_id,
      :talkjs_token,
      :ban,
      :login_locations,
      :age_verifications,
      :last_login_method,
      :match_count,
      :blocked_by_count
    ]

    includes profile: [:images, :prompts, :preferences, :custom_weights, :advanced_filters],
             preferences: [:email_notifications, :push_notifications, :privacy],
             entitlements: [],
             connections: [],
             passkeys: []
  end

  postgres do
    table "users"
    repo Flirtual.Repo
    # Ecto migrations own the table.
    migrate? false
  end

  actions do
    defaults [:read]
  end

  policies do
    policy action_type(:read) do
      forbid_if expr(not is_nil(^actor(:banned_at)))
      authorize_if expr(id == ^actor(:id))
      authorize_if {Checks.ActorHasTag, tag: :moderator}
      authorize_if expr(status == :visible and not exists(blocks, target_id == ^actor(:id)))
    end
  end

  attributes do
    attribute :id, AshLegacyShortUUID, primary_key?: true, allow_nil?: false, public?: true

    attribute :status, :atom,
      constraints: [one_of: [:visible, :finished_profile, :onboarded, :registered]],
      allow_nil?: false,
      public?: true

    attribute :tags, {:array, :atom}, allow_nil?: false, public?: true

    for field <- [
          :email,
          :previous_email,
          :phone_number,
          :slug,
          :talkjs_signature,
          :stripe_id,
          :chargebee_id,
          :moderator_message,
          :moderator_note
        ] do
      attribute field, :string, public?: true
    end

    for field <- [:apns_tokens, :fcm_tokens, :platforms, :news] do
      attribute field, {:array, :string}, public?: true
    end

    attribute :push_count, :integer, public?: true
    attribute :rating_prompts, :integer, public?: true
    attribute :revenuecat_id, AshLegacyShortUUID, public?: true
    attribute :born_at, :date, public?: true

    for field <- [
          :email_confirmed_at,
          :phone_confirmed_at,
          :deactivated_at,
          :banned_at,
          :auto_shadowbanned_at,
          :indef_shadowbanned_at,
          :warn_shadowbanned_at,
          :payments_banned_at,
          :tns_discord_in_biography,
          :created_at,
          :updated_at
        ] do
      attribute field, :utc_datetime, public?: true
    end

    attribute :exact_active_at, :utc_datetime, source: :active_at
    attribute :password_hash, :string, sensitive?: true
  end

  relationships do
    has_one :profile, Profile do
      destination_attribute :user_id
      public? true
    end

    has_one :preferences, Preferences do
      destination_attribute :user_id
      public? true
    end

    has_many :entitlements, Entitlement do
      destination_attribute :user_id
      public? true
    end

    has_many :connections, Connection do
      destination_attribute :user_id
      public? true
    end

    has_many :passkeys, Passkey do
      destination_attribute :user_id
      public? true
    end

    has_many :blocks, Block do
      destination_attribute :profile_id
    end

    has_many :blocked_by, Block do
      destination_attribute :target_id
    end

    has_many :likes_sent, LikesAndPasses do
      destination_attribute :profile_id
    end

    has_many :likes_received, LikesAndPasses do
      destination_attribute :target_id
    end
  end

  calculations do
    calculate :matched,
              :boolean,
              expr(
                exists(likes_sent, target_id == ^actor(:id) and type == :like) and
                  exists(likes_received, profile_id == ^actor(:id) and type == :like)
              )

    calculate :has_password, :boolean, expr(not is_nil(password_hash)), public?: true
    calculate :age, :integer, {Computed, field: :age}, public?: true
    calculate :active_at, :utc_datetime, {Computed, field: :active_at}, public?: true
    calculate :talkjs_id, :string, {Computed, field: :talkjs_id}, public?: true
    calculate :talkjs_token, :string, {Computed, field: :talkjs_token}, public?: true
    calculate :ban, :map, {Computed, field: :ban}, public?: true

    calculate :login_locations, {:array, :string}, {Computed, field: :login_locations},
      public?: true

    calculate :age_verifications, {:array, :map}, {Computed, field: :age_verifications},
      public?: true

    calculate :last_login_method, :string, {Computed, field: :last_login_method}, public?: true
  end

  aggregates do
    count :match_count, :likes_sent do
      field :target_id
      uniq? true

      filter expr(
               type == :like and
                 exists(
                   LikesAndPasses,
                   profile_id == parent(target_id) and target_id == parent(profile_id) and
                     type == :like
                 )
             )

      public? true
    end

    count :blocked_by_count, :blocked_by, public?: true
  end
end
