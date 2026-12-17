defmodule Flirtual.Accounts.LegacySession do
  @moduledoc """
  A session from before sessions became AshAuthentication tokens. Its rows are read only to
  convert an old cookie (`Flirtual.Accounts.Sessions.from_legacy/1`) and to give the session
  converted from one its sign-in method, and go once they expire.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  require Ash.Query

  alias Flirtual.LegacyShortUUID

  # However recently it was used, a session ends a year after it began.
  @lifetime 31_556_952

  @match_seconds 5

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

    read :began_at do
      description "The user's session that began at `began_at`, within a few seconds."
      get? true
      argument :user_id, LegacyShortUUID, allow_nil?: false
      argument :began_at, :utc_datetime, allow_nil?: false

      filter expr(
               user_id == ^arg(:user_id) and
                 created_at >= datetime_add(^arg(:began_at), -@match_seconds, :second) and
                 created_at <= datetime_add(^arg(:began_at), @match_seconds, :second)
             )

      prepare build(sort: [created_at: :desc], limit: 1)
    end

    read :of_user do
      description "Every session of a user's."
      argument :user_id, LegacyShortUUID, allow_nil?: false
      filter expr(user_id == ^arg(:user_id))
    end

    update :converted do
      description "Expires the session `grace` seconds from now, unless it expires sooner."
      argument :grace, :integer, allow_nil?: false

      change atomic_update(
               :expire_at,
               expr(
                 if expire_at < from_now(^arg(:grace), :second),
                   do: expire_at,
                   else: from_now(^arg(:grace), :second)
               )
             )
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
    attribute :id, LegacyShortUUID, primary_key?: true, allow_nil?: false
    attribute :user_id, LegacyShortUUID, allow_nil?: false
    attribute :sudoer_id, LegacyShortUUID
    attribute :hashed_token, :binary, allow_nil?: false, sensitive?: true
    attribute :expire_at, :utc_datetime
    attribute :method, :string

    create_timestamp :created_at, type: :utc_datetime
    update_timestamp :updated_at, type: :utc_datetime
  end
end
