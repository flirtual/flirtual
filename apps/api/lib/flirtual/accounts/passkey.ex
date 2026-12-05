defmodule Flirtual.Accounts.Passkey do
  @moduledoc "A WebAuthn credential, readable only by its user."
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  postgres do
    table "user_passkeys"
    repo Flirtual.Repo

    references do
      reference :user, on_delete: :delete, index?: true
    end
  end

  actions do
    defaults [:read]
  end

  policies do
    policy action_type(:read) do
      authorize_if expr(user_id == ^actor(:id))
    end
  end

  attributes do
    attribute :id, Flirtual.AshLegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      public?: true

    attribute :credential_id, :binary, allow_nil?: false
    attribute :cose_key, :binary, allow_nil?: false
    attribute :aaguid, :uuid, allow_nil?: false, public?: true
    attribute :created_at, :utc_datetime, allow_nil?: false, public?: true
  end

  relationships do
    belongs_to :user, Flirtual.Accounts.User, attribute_type: Flirtual.AshLegacyShortUUID
  end

  identities do
    identity :credential_id, [:credential_id]
  end
end
