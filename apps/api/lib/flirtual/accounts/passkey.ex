defmodule Flirtual.Accounts.Passkey do
  @moduledoc "A WebAuthn credential, readable only by its user."
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshGraphql.Resource, AshRest.Resource]

  graphql do
    type :passkey
  end

  postgres do
    table "user_passkeys"
    repo Flirtual.Repo
    migrate? false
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

    attribute :user_id, Flirtual.AshLegacyShortUUID, allow_nil?: false
    attribute :aaguid, :uuid, public?: true
    attribute :created_at, :utc_datetime, public?: true
  end
end
