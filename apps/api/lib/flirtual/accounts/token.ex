defmodule Flirtual.Accounts.Token do
  @moduledoc """
  AshAuthentication's tokens, every one stored: a signed-in session is a token of purpose
  `user`, named by its `jti`. Its `expires_at` slides forward while the session is used
  (`Flirtual.Accounts.Sessions`), up to the expiry signed into the token itself. It also holds
  when the session began, its sign-in method, and the IP address and platform it was last used
  from.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshAuthentication.TokenResource]

  postgres do
    table "tokens"
    repo Flirtual.Repo

    references do
      reference :user, on_delete: :delete
    end

    custom_indexes do
      # A user's sessions, to sign them out of the others.
      index [:subject]
      index [:user_id]
    end
  end

  token do
    domain Flirtual.Accounts
  end

  actions do
    defaults [:read]

    create :store_token do
      description "Stores a token AshAuthentication issued, and the user it's for, if any."
      upsert? true
      accept [:extra_data, :purpose]
      argument :token, :string, allow_nil?: false, sensitive?: true
      change AshAuthentication.TokenResource.StoreTokenChange
      change Flirtual.Accounts.Token.SetUser
    end

    update :slide do
      description "Moves a session's idle expiry and records its IP address and platform."

      argument :expires_at, :utc_datetime, allow_nil?: false
      argument :signed_in_at, :utc_datetime
      argument :ip_address, Flirtual.Types.Inet
      argument :platform, :string

      change set_attribute(:expires_at, arg(:expires_at))

      change atomic_update(
               :signed_in_at,
               expr(if is_nil(signed_in_at), do: ^arg(:signed_in_at), else: signed_in_at)
             )

      change atomic_update(
               :ip_address,
               expr(if is_nil(^arg(:ip_address)), do: ip_address, else: ^arg(:ip_address))
             )

      change atomic_update(
               :platform,
               expr(if is_nil(^arg(:platform)), do: platform, else: ^arg(:platform))
             )
    end

    update :record_method do
      description "Records how the session's user signed in."
      accept [:method]
    end
  end

  policies do
    bypass AshAuthentication.Checks.AshAuthenticationInteraction do
      authorize_if always()
    end

    policy action([
             :get_token,
             :store_confirmation_changes,
             :get_confirmation_changes,
             :revoked?,
             :revoke_all_stored_for_subject,
             :revoke_jti_insert,
             :revoke_jti,
             :revoke_token_insert,
             :revoke_token,
             :read_expired,
             :expunge_expired,
             :read,
             :store_token,
             :slide,
             :record_method
           ]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :user_id, Flirtual.LegacyShortUUID
    attribute :signed_in_at, :utc_datetime, public?: true, description: "When the session began."
    attribute :method, :string, public?: true, description: "How the session began."

    attribute :ip_address, Flirtual.Types.Inet,
      public?: true,
      description: "The IP address it was last used from."

    attribute :platform, :string, public?: true, description: "The platform it was last used on."
  end

  @doc "The id of the user a token's subject names (`user?id=…`)."
  def user_id(subject) do
    with %URI{path: "user", query: query} when is_binary(query) <- URI.parse(subject),
         %{"id" => user_id} <- URI.decode_query(query),
         do: {:ok, user_id},
         else: (_ -> :error)
  end

  relationships do
    belongs_to :user, Flirtual.Accounts.User, define_attribute?: false
  end
end
