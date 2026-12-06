defmodule Flirtual.Accounts.Session do
  @moduledoc """
  A signed-in session: a stored `Flirtual.Accounts.Token` of purpose `user`, as its user sees it.
  Reads the `tokens` table, which `Flirtual.Accounts.Token` owns and migrates.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.Accounts.User
  alias Flirtual.AshLegacyShortUUID

  require Ash.Query

  rest do
    load [:sudoer_id]

    includes user: [
               profile: [:images, :prompts, :preferences, :custom_weights, :advanced_filters],
               preferences: [:email_notifications, :push_notifications, :privacy],
               entitlements: [],
               connections: [],
               passkeys: []
             ]
  end

  postgres do
    table "tokens"
    repo Flirtual.Repo
    migrate? false
  end

  resource do
    base_filter expr(purpose == "user")
  end

  actions do
    read :current do
      description "The session this request was made in."
      get? true

      prepare fn query, _context ->
        case query.context[:session] do
          %{id: jti} -> Ash.Query.filter(query, id == ^jti)
          _ -> Ash.Query.filter(query, false)
        end
      end
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if expr(user_id == ^actor(:id))
    end
  end

  attributes do
    attribute :id, :string, source: :jti, primary_key?: true, allow_nil?: false, public?: true
    attribute :user_id, AshLegacyShortUUID, allow_nil?: false, public?: true
    attribute :created_at, :utc_datetime_usec, allow_nil?: false, public?: true

    attribute :expires_at, :utc_datetime,
      allow_nil?: false,
      public?: true,
      description: "When it ends unless used again; using it moves this on."

    attribute :purpose, :string, allow_nil?: false
    attribute :extra_data, :map
  end

  relationships do
    belongs_to :user, User, define_attribute?: false, public?: true
  end

  calculations do
    calculate :sudoer_id,
              :string,
              expr(get_path(extra_data, [:sudoer])),
              public?: true,
              description: "The moderator signed in as this user, if it's theirs to act as."
  end
end
