defmodule Flirtual.Accounts.Token do
  @moduledoc """
  AshAuthentication's tokens, every one stored: a signed-in session is a token of purpose
  `user`, named by its `jti`. Its `expires_at` slides forward while the session is used
  (`Flirtual.Accounts.Sessions`), up to the expiry signed into the token itself.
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
      description "Moves a session's idle expiry."
      argument :expires_at, :utc_datetime, allow_nil?: false
      change set_attribute(:expires_at, arg(:expires_at))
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
             :slide
           ]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :user_id, Flirtual.AshLegacyShortUUID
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
