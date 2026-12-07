defmodule Flirtual.Accounts.LegacySession do
  @moduledoc """
  A session from before sessions became AshAuthentication tokens. Its rows are read only to
  convert an old cookie (`Flirtual.Accounts.Sessions.from_legacy/1`), and go once they expire.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  require Ash.Query

  alias Flirtual.AshLegacyShortUUID

  # However recently it was used, a session ends a year after it began.
  @lifetime 31_556_952

  postgres do
    table "sessions"
    repo Flirtual.Repo
    migrate? false
  end

  actions do
    defaults [:read, :destroy]

    read :by_token do
      description "The unexpired session an old cookie's token names."
      get? true
      argument :token, :binary, allow_nil?: false, sensitive?: true
      filter expr(expire_at > now() and created_at > ago(@lifetime, :second))

      prepare fn query, _context ->
        hashed_token = :crypto.hash(:sha256, query.arguments.token)
        Ash.Query.filter(query, hashed_token == ^hashed_token)
      end
    end

    read :of_user do
      description "Every session of a user's."
      argument :user_id, AshLegacyShortUUID, allow_nil?: false
      filter expr(user_id == ^arg(:user_id))
    end

    read :expired do
      description "Sessions that can no longer be converted."
      filter expr(expire_at <= now() or created_at <= ago(@lifetime, :second))
    end
  end

  policies do
    policy always() do
      description "nobody: only the system, past policies"
      forbid_if always()
    end
  end

  attributes do
    attribute :id, AshLegacyShortUUID, primary_key?: true, allow_nil?: false
    attribute :user_id, AshLegacyShortUUID, allow_nil?: false
    attribute :sudoer_id, AshLegacyShortUUID
    attribute :hashed_token, :binary, allow_nil?: false, sensitive?: true
    attribute :expire_at, :utc_datetime

    create_timestamp :created_at, type: :utc_datetime
    update_timestamp :updated_at, type: :utc_datetime
  end
end
