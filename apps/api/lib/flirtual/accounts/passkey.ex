defmodule Flirtual.Accounts.Passkey do
  @moduledoc """
  A WebAuthn credential, readable only by its user: the passkey strategy's credential resource
  on `Flirtual.Accounts.User`. Adding one runs the registration ceremony against a challenge
  from `:registration_options`; signing in with one is the user's `sign_in_with_passkey`.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.Accounts.Passkey.{Register, RegistrationOptions}

  postgres do
    table "user_passkeys"
    repo Flirtual.Repo
    migration_defaults created_at: "nil"

    references do
      reference :user, on_delete: :delete, index?: true
    end
  end

  actions do
    defaults [:read]

    read :for_user do
      description "The passkeys of the user an id names, or of the signed-in user for `me`."
      argument :user_id, Flirtual.Accounts.UserReference, allow_nil?: false

      prepare {Flirtual.Accounts.Preparations.FilterByReference,
               argument: :user_id, field: :user_id}
    end

    action :registration_options, :map do
      description """
      The options to create a passkey with (`navigator.credentials.create`), binary fields in
      base64url, and the challenge token to send back with it.
      """

      constraints fields: [
                    challenge: [type: :string, allow_nil?: false],
                    options: [type: :map, allow_nil?: false]
                  ]

      argument :user_id, Flirtual.Accounts.UserReference, allow_nil?: false

      run RegistrationOptions
    end

    create :create do
      description "Adds a passkey from a registration ceremony's answer to `registration_options`."
      accept []

      argument :user_id, Flirtual.Accounts.UserReference, allow_nil?: false
      argument :challenge, :string, allow_nil?: false, sensitive?: true
      argument :attestation_object, :string, allow_nil?: false
      argument :client_data_json, :string, allow_nil?: false

      change relate_actor(:user)
      change Register
    end

    # The strategy's own write, after each sign-in.
    update :update do
      accept [:sign_count, :last_used_at]
    end

    destroy :destroy do
      primary? true
    end
  end

  policies do
    bypass AshAuthentication.Checks.AshAuthenticationInteraction do
      authorize_if always()
    end

    policy action_type(:read) do
      authorize_if expr(user_id == ^actor(:id))
    end

    policy action([:registration_options, :create]) do
      authorize_if {Flirtual.Checks.ActorReferenced, argument: :user_id}
    end

    policy action(:destroy) do
      authorize_if expr(user_id == ^actor(:id))
    end

    policy action([:update]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :id, Flirtual.LegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      public?: true,
      default: &Flirtual.LegacyShortUUID.generate/0

    attribute :credential_id, :binary, allow_nil?: false
    attribute :public_key, AshAuthentication.Strategy.WebAuthn.CoseKey, allow_nil?: false
    # The key as Erlang terms, from before AshAuthentication; `public_key` holds it now.
    attribute :cose_key, :binary
    attribute :sign_count, :integer, allow_nil?: false, default: 0
    attribute :aaguid, :uuid, allow_nil?: false, public?: true
    attribute :last_used_at, :utc_datetime_usec

    attribute :created_at, :utc_datetime,
      allow_nil?: false,
      public?: true,
      default: &DateTime.utc_now/0
  end

  relationships do
    belongs_to :user, Flirtual.Accounts.User, attribute_type: Flirtual.LegacyShortUUID
  end

  identities do
    identity :credential_id, [:credential_id]
  end
end
