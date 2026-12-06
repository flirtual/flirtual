defmodule Flirtual.Accounts.Session do
  @moduledoc """
  A signed-in session: a stored `Flirtual.Accounts.Token` of purpose `user`, as its user sees it.
  Reads the `tokens` table, which `Flirtual.Accounts.Token` owns and migrates.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource, AshRateLimiter]

  alias Flirtual.Accounts.{Sessions, User}
  alias Flirtual.User.SessionTransfer
  alias Flirtual.AshLegacyShortUUID

  require Ash.Query

  rest do
    load [:sudoer_id, :leaked_password]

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

  rate_limit do
    backend(Flirtual.RateLimiter)

    action :transfer,
      limit: 10,
      per: :timer.minutes(15),
      key: &Flirtual.RateLimiter.per_actor/2
  end

  actions do
    action :sign_out do
      description "Ends the session this request was made in."

      run fn input, _context ->
        with {:ok, _user_id} <- Sessions.take(input.context.session.id), do: :ok
      end
    end

    action :transfer, :map do
      description """
      A single-use token that carries this session over to another origin for a minute: the
      session transfer worker's, redeemed at `/v1/session/transfer/:token`.
      """

      constraints fields: [token: [type: :string, allow_nil?: false]]

      run fn input, _context ->
        with {:ok, transfer} <- SessionTransfer.create(input.context.session.id),
             do: {:ok, %{token: transfer.token}}
      end
    end

    action :stop_impersonating, :struct do
      description """
      Ends acting as someone else, signing the admin who was back in as themselves, in a
      session of their own.
      """

      constraints instance_of: User
      run Flirtual.Accounts.Actions.StopImpersonating
    end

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

    policy action(:sign_out) do
      description "anyone signed in, banned or not"
      authorize_if actor_present()
    end

    policy action(:transfer) do
      description "anyone signed in"
      authorize_if actor_present()
    end

    policy action(:stop_impersonating) do
      description "an admin acting as someone"
      authorize_if Flirtual.Checks.Impersonating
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

    calculate :leaked_password,
              :boolean,
              expr(not is_nil(get_path(extra_data, [:leaked_password]))),
              public?: true,
              description:
                "Whether it was signed in to with a password Have I Been Pwned lists, to change."
  end
end
