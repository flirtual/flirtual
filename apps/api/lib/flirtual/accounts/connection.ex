defmodule Flirtual.Accounts.Connection do
  @moduledoc """
  An account linked through OAuth. Its user and moderators see every one; a match sees the
  providers `Flirtual.Connection.visible?/1` allows.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshGraphql.Resource, AshRest.Resource]

  alias Flirtual.Accounts.{Checks, User}
  alias Flirtual.AshLegacyShortUUID

  graphql do
    type :connection
  end

  rest do
    load [:avatar_url, :url]
  end

  postgres do
    table "connections"
    repo Flirtual.Repo
    migrate? false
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
    attribute :uid, :string, allow_nil?: false, public?: true
    attribute :display_name, :string, public?: true
    attribute :avatar, :string
    attribute :updated_at, :utc_datetime, public?: true
  end

  relationships do
    belongs_to :user, User, attribute_type: AshLegacyShortUUID, allow_nil?: false
  end

  calculations do
    calculate :avatar_url,
              :string,
              {Flirtual.Accounts.Connection.ProviderUrl, function: :profile_avatar_url},
              public?: true

    calculate :url, :string, {Flirtual.Accounts.Connection.ProviderUrl, function: :profile_url},
      public?: true
  end
end
