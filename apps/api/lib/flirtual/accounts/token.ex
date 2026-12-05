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

    custom_indexes do
      # A user's sessions, to sign them out of the others.
      index [:subject]
    end
  end

  token do
    domain Flirtual.Accounts
  end

  actions do
    defaults [:read]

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
  end
end
