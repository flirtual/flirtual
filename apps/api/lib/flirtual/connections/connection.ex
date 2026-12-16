defmodule Flirtual.Connections.Connection do
  @moduledoc """
  An account on another service, linked through OAuth. Its user and moderators see every one; a
  match sees the types `Flirtual.Connections.Providers.visible_to_matches/0` lists. The OAuth
  tokens are kept only to revoke the grant, and are stored encrypted.
  """
  use Ash.Resource,
    domain: Flirtual.Connections,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshCloak, AshRest.Resource]

  alias Flirtual.Accounts.User
  alias Flirtual.{Checks, LegacyShortUUID}
  alias Flirtual.Connections.{Providers, Signals, Type}

  alias Flirtual.Connections.Connection.{
    ClearProfileDiscord,
    FlagDuplicate,
    Link,
    RevokeGrant,
    Validations
  }

  rest do
    load [:avatar_url, :url]
  end

  postgres do
    table "connections"
    repo Flirtual.Repo
    migration_types type: :citext

    references do
      reference :user, on_delete: :delete, match_type: :full
    end
  end

  cloak do
    vault Flirtual.Vault.Connections
    attributes [:access_token, :refresh_token]
    encrypt_nil? false
  end

  actions do
    defaults [:read]

    read :for_user do
      description "The connections of the user an id names."
      argument :user_id, Flirtual.LegacyShortUUID, allow_nil?: false

      prepare {Flirtual.Accounts.Preparations.FilterByReference,
               argument: :user_id, field: :user_id}
    end

    read :by_account do
      description """
      The connection to one account on a provider, whoever it belongs to, unless their account
      is deleted.
      """

      get? true
      argument :type, Type, allow_nil?: false
      argument :uid, :string, allow_nil?: false
      filter expr(type == ^arg(:type) and uid == ^arg(:uid) and is_nil(user.deleted_at))
    end

    action :link_with_token, :atom do
      description "Links the account a native sign-in SDK's id token vouches for to the actor."
      constraints one_of: [:linked, :already_linked]

      argument :user_id, Flirtual.LegacyShortUUID, allow_nil?: false
      argument :type, :atom, allow_nil?: false, constraints: [one_of: [:apple, :google]]

      argument :id_token, :string,
        allow_nil?: false,
        sensitive?: true,
        description: "What the native sign-in SDK gave."

      argument :authorization_code, :string,
        sensitive?: true,
        description: "Apple's, beside the id token: kept to revoke the link later."

      run Flirtual.Connections.Connection.LinkWithToken
    end

    action :link, :atom do
      description """
      Links an account the provider has just vouched for to the actor: a new one is created, the
      actor's own has its tokens and scope refreshed, and one linked to someone else moves to the
      actor if its type allows. Never reachable over REST, since the account is trusted as given.
      """

      constraints one_of: [:linked, :already_linked]
      argument :type, Type, allow_nil?: false

      argument :account, :map,
        allow_nil?: false,
        sensitive?: true,
        constraints: [
          fields: [
            uid: [type: :string, allow_nil?: false],
            display_name: [type: :string],
            avatar: [type: :string],
            email: [type: :string],
            access_token: [type: :string],
            refresh_token: [type: :string],
            scope: [type: {:array, :string}]
          ]
        ]

      run Link
    end

    create :create do
      description "A new connection for the actor. Run by `:link`."
      accept [:type, :uid, :display_name, :avatar, :access_token, :refresh_token, :scope]
      change relate_actor(:user)
      validate {Validations.ProviderEnabled, []}
      change {ClearProfileDiscord, []}
    end

    update :reauthorize do
      description "Stores tokens and scope the provider granted again. Run by `:link`."
      accept [:access_token, :refresh_token, :scope]
    end

    update :refresh_profile do
      description "Stores the name and avatar the provider shows now."
      accept [:display_name, :avatar]
    end

    update :transfer do
      description """
      Moves a connection to the actor, who just proved they hold the account, and flags the two
      users as possible duplicates. Run by `:link`.
      """

      require_atomic? false
      accept [:access_token, :refresh_token, :scope]
      validate {Validations.Transferable, []}
      change relate_actor(:user)
      change {FlagDuplicate, []}
    end

    destroy :unlink do
      description "Unlinks one of the actor's own connections, and revokes its grant."
      require_atomic? false
      validate {Validations.KeepsEmail, []}

      emit Signals, :connection_removed
    end

    destroy :remove do
      description "Removes a connection with its user's account, and revokes its grant."

      emit Signals, :connection_removed
    end

    update :revoke do
      description """
      Revokes a connection's grant and forgets its tokens, keeping the connection: one of a
      retained account its user deleted.
      """

      change set_attribute(:encrypted_access_token, nil)
      change set_attribute(:encrypted_refresh_token, nil)

      emit Signals, :connection_removed,
        fields: [type: :type],
        values: [
          encrypted_access_token: previous(:encrypted_access_token),
          encrypted_refresh_token: previous(:encrypted_refresh_token)
        ]
    end

    action :revoke_grant do
      description "Asks the provider to revoke a removed connection's grant."
      argument :signal, Signals.ConnectionRemoved, allow_nil?: false
      run RevokeGrant
    end
  end

  policies do
    policy action_type(:read) do
      description "its user and moderators see every connection; a match sees the shared types"
      authorize_if {Checks.SelfOrModerator, owner: :user_id}
      authorize_if expr(type in ^Providers.visible_to_matches() and user.matched)
    end

    policy action(:link) do
      description "a signed-in user links accounts to themselves"
      authorize_if actor_present()
    end

    policy action(:link_with_token) do
      description "a signed-in user links accounts to themselves"
      authorize_if {Flirtual.Checks.ActorReferenced, argument: :user_id}
    end

    policy action(:create) do
      description "a connection is created for the actor"
      authorize_if relating_to_actor(:user)
    end

    policy action([:reauthorize, :unlink]) do
      description "the connection's user"
      authorize_if expr(user_id == ^actor(:id))
    end

    policy action([:transfer, :remove, :revoke]) do
      description "only `:link` and account deletion, which skip authorization, move or remove another user's connection"
      forbid_if always()
    end

    policy action(:revoke_grant) do
      description "AshOban, delivering `connection_removed`"
      authorize_if AshOban.Checks.AshObanInteraction
    end

    policy action([:refresh_profile]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :id, LegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      public?: true,
      default: &Ecto.UUID.generate/0

    attribute :type, Type, allow_nil?: false, public?: true
    attribute :uid, :string, public?: true
    attribute :display_name, :string, allow_nil?: false, public?: true
    attribute :avatar, :string
    attribute :access_token, :string
    attribute :refresh_token, :string
    attribute :scope, {:array, :string}
    create_timestamp :created_at, type: :utc_datetime
    update_timestamp :updated_at, type: :utc_datetime, public?: true
  end

  relationships do
    belongs_to :user, User, attribute_type: LegacyShortUUID, allow_nil?: false
  end

  signals_in do
    from Signals do
      on :connection_removed, :revoke_grant, delivery: {AshOban.Signals, queue: :connections}
    end
  end

  calculations do
    calculate :avatar_url,
              :string,
              {Flirtual.Connections.Connection.ProviderUrl, function: :profile_avatar_url},
              public?: true

    calculate :url,
              :string,
              {Flirtual.Connections.Connection.ProviderUrl, function: :profile_url},
              public?: true
  end

  identities do
    identity :user_id_type, [:user_id, :type]
  end
end
