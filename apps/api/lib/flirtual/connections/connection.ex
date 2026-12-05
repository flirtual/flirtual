defmodule Flirtual.Connections.Connection do
  @moduledoc """
  An account linked through OAuth. Its user and moderators see every one; a match sees the
  providers `Flirtual.Connection.visible?/1` allows.
  """
  use Ash.Resource,
    domain: Flirtual.Connections,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.Accounts.User
  alias Flirtual.{AshLegacyShortUUID, Checks}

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

  actions do
    defaults [:read]
  end

  policies do
    policy action_type(:read) do
      authorize_if {Checks.SelfOrModerator, owner: :user_id}
      authorize_if expr(type in ^Flirtual.Connection.visible_types() and user.matched)
    end
  end

  attributes do
    attribute :id, AshLegacyShortUUID, primary_key?: true, allow_nil?: false
    attribute :type, :atom, allow_nil?: false, public?: true
    attribute :uid, :string, public?: true
    attribute :display_name, :string, allow_nil?: false, public?: true
    attribute :avatar, :string
    attribute :access_token, :string, sensitive?: true
    attribute :refresh_token, :string, sensitive?: true
    attribute :scope, {:array, :string}
    attribute :created_at, :utc_datetime, allow_nil?: false
    attribute :updated_at, :utc_datetime, allow_nil?: false, public?: true
  end

  relationships do
    belongs_to :user, User, attribute_type: AshLegacyShortUUID, allow_nil?: false
  end

  calculations do
    calculate :avatar_url,
              :string,
              {Flirtual.Connections.Connection.ProviderUrl, function: :profile_avatar_url},
              public?: true

    calculate :url,
              :string,
              {Flirtual.Connections.Connection.ProviderUrl, function: :profile_url}, public?: true
  end

  identities do
    identity :user_id_type, [:user_id, :type]
  end
end
