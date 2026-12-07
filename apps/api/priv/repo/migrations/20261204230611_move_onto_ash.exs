defmodule Flirtual.Repo.Migrations.MoveOntoAsh do
  @moduledoc """
  The API moves onto Ash. Its resources mostly map the existing tables; this adds what they
  need besides, and moves the data whose shape changed.

  - Ash's SQL functions (`mix ash_postgres.generate_migrations`'s extensions).
  - Defaults the database now stamps: ids and timestamps the resources leave to it.
  - `users.moderation_status` and `reports.status` are the lifecycles, backfilled and held in
    step with the timestamps by check constraints. `appeals` takes the appeals `appealed`
    events recorded, one per ban.
  - Receipts for billing webhooks and Yoti's age verification notifications.
  - AshAuthentication's `tokens`: a session is now a token, named by its `jti`, and keeps the
    id of the user its subject names. Logins forget the old sessions they opened (nothing reads
    them); session transfers are signed tokens now, so their table goes.
  - A passkey's public key, as CBOR in `public_key`, with its signature count; `cose_key`
    stays until the old controllers are gone.
  - Connections' OAuth tokens, encrypted into `encrypted_*` columns by the resource's own
    `:reauthorize`. The plaintext columns stay, cleared, until a later migration drops them,
    since machines still running the previous release select them while this one deploys.
  """
  use Ecto.Migration

  import Ecto.Query

  def up do
    install_ash_functions()

    execute """
    alter table profile_advanced_filters
      add constraint profile_advanced_filters_pkey
      primary key using index profile_advanced_filters_profile_id_kind_category_value_index
    """

    for table <- [:users, :entitlements, :profile_images, :connections] do
      alter table(table) do
        modify :created_at, :utc_datetime, default: fragment("(now() AT TIME ZONE 'utc')")
        modify :updated_at, :utc_datetime, default: fragment("(now() AT TIME ZONE 'utc')")
      end
    end

    alter table(:profiles) do
      modify :updated_at, :utc_datetime, default: fragment("(now() AT TIME ZONE 'utc')")
    end

    alter table(:profile_advanced_filters) do
      modify :created_at, :utc_datetime, default: fragment("(now() AT TIME ZONE 'utc')")
    end

    for table <- [:entitlements, :connections] do
      alter table(table) do
        modify :id, :uuid, default: fragment("gen_random_uuid()")
      end
    end

    alter table(:verifications) do
      add :leaked_password, :boolean, null: false, default: false
    end

    moderation()
    receipts(:billing_webhook_receipts, :inserted_at, :utc_datetime_usec)
    receipts(:age_verification_receipts, :created_at, :utc_datetime)
    tokens()
    passkeys()
    encrypt_connection_tokens()
  end

  defp moderation do
    alter table(:users) do
      add :moderation_status, :text, null: false, default: "active"
    end

    execute """
    update users set moderation_status = case
      when banned_at is not null then 'banned'
      when coalesce(auto_shadowbanned_at, indef_shadowbanned_at, warn_shadowbanned_at) is not null
        then 'shadowbanned'
      else 'active'
    end
    where banned_at is not null
      or coalesce(auto_shadowbanned_at, indef_shadowbanned_at, warn_shadowbanned_at) is not null
    """

    create constraint(:users, :moderation_status_matches_bans,
             check: """
               (moderation_status = 'banned') = (banned_at IS NOT NULL)
             AND (moderation_status = 'shadowbanned') = (
               banned_at IS NULL
               AND coalesce(auto_shadowbanned_at, indef_shadowbanned_at, warn_shadowbanned_at) IS NOT NULL
             )
             """
           )

    alter table(:reports) do
      add :status, :text, null: false, default: "open"
    end

    execute "update reports set status = 'reviewed' where reviewed_at is not null"

    create constraint(:reports, :reports_status_matches_reviewed_at,
             check: "(status = 'reviewed') = (reviewed_at IS NOT NULL)"
           )

    create table(:appeals, primary_key: false) do
      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true
      add :status, :text, null: false, default: "pending"
      add :message, :text, null: false
      add :ban_id, :uuid
      add :created_at, :utc_datetime, null: false, default: fragment("(now() AT TIME ZONE 'utc')")
      add :updated_at, :utc_datetime, null: false, default: fragment("(now() AT TIME ZONE 'utc')")

      add :user_id,
          references(:users,
            column: :id,
            name: "appeals_user_id_fkey",
            type: :uuid,
            prefix: "public",
            on_delete: :delete_all
          ),
          null: false
    end

    create index(:appeals, [:user_id])

    flush()
    backfill_appeals()
  end

  # An `appealed` event names the ban it appealed by its short id in `details.ban_id`. The
  # appeal was granted if that ban has since been lifted.
  defp backfill_appeals do
    %{rows: rows} =
      repo().query!("""
      select event.id, event.user_id, coalesce(event.message, ''), event.details->>'ban_id',
        event.created_at, ban.revoked_at is not null
      from moderation_events event
      join users on users.id = event.user_id
      left join moderation_events ban on ban.type = 'banned'
        and ban.user_id = event.user_id
        and ban.created_at <= event.created_at
        and not exists (
          select from moderation_events later
          where later.type = 'banned' and later.user_id = event.user_id
            and later.created_at > ban.created_at and later.created_at <= event.created_at
        )
      where event.type = 'appealed'
      """)

    for [id, user_id, message, ban_id, created_at, granted?] <- rows do
      repo().query!(
        """
        insert into appeals (id, user_id, message, ban_id, status, created_at, updated_at)
        values ($1, $2, $3, $4, $5, $6, $6)
        """,
        [
          id,
          user_id,
          message,
          ban_uuid(ban_id),
          if(granted?, do: "granted", else: "pending"),
          created_at
        ]
      )
    end
  end

  defp ban_uuid(nil), do: nil

  defp ban_uuid(short_id) do
    with {:ok, uuid} <- Flirtual.LegacyShortUUID.decode(short_id),
         {:ok, binary} <- Ecto.UUID.dump(uuid) do
      binary
    else
      _ -> nil
    end
  end

  # The ledger of a provider's notifications, each processed once.
  defp receipts(table, created_at, timestamp_type) do
    create table(table, primary_key: false) do
      add created_at, timestamp_type,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :updated_at, timestamp_type,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :id, :uuid, null: false, default: fragment("gen_random_uuid()"), primary_key: true
      add :provider, :text, null: false
      add :external_event_id, :text, null: false
      add :external_event_type, :text
      add :payload, :map, null: false
      add :payload_digest, :text, null: false
      add :status, :text, null: false, default: "received"
      add :fencing_token, :bigint, null: false, default: 0
      add :lease_expires_at, :utc_datetime_usec
      add :error_class, :text
      add :attempts, :bigint, null: false, default: 0
    end

    create unique_index(table, [:provider, :external_event_id],
             name: "#{table}_unique_ingest_index"
           )
  end

  defp tokens do
    create table(:tokens, primary_key: false) do
      add :updated_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :created_at, :utc_datetime_usec,
        null: false,
        default: fragment("(now() AT TIME ZONE 'utc')")

      add :extra_data, :map
      add :purpose, :text, null: false
      add :expires_at, :utc_datetime, null: false
      add :subject, :text, null: false
      add :jti, :text, null: false, primary_key: true

      add :user_id,
          references(:users,
            column: :id,
            name: "tokens_user_id_fkey",
            type: :uuid,
            prefix: "public",
            on_delete: :delete_all
          )
    end

    create index(:tokens, [:subject])
    create index(:tokens, [:user_id])

    drop table(:session_transfers)

    alter table(:logins) do
      remove :session_id
      add :session_id, references(:tokens, column: :jti, type: :text, on_delete: :nilify_all)
    end

    create index(:logins, [:session_id])
  end

  defp passkeys do
    alter table(:user_passkeys) do
      add :public_key, :binary
      add :sign_count, :bigint, null: false, default: 0
      add :last_used_at, :utc_datetime_usec
      modify :cose_key, :binary, null: true
    end

    flush()

    %{rows: rows} = repo().query!("select id, cose_key from user_passkeys")

    for [id, cose_key] <- rows do
      {:ok, public_key} =
        Ash.Type.dump_to_native(
          AshAuthentication.Strategy.WebAuthn.CoseKey,
          :erlang.binary_to_term(cose_key, [:safe]),
          []
        )

      repo().query!("update user_passkeys set public_key = $1 where id = $2", [public_key, id])
    end

    alter table(:user_passkeys) do
      modify :public_key, :binary, null: false
    end
  end

  defp encrypt_connection_tokens do
    alter table(:connections) do
      add :encrypted_access_token, :binary
      add :encrypted_refresh_token, :binary
    end

    flush()

    # Started here when the app isn't, as in a release's migrate; stopped again below.
    vault =
      case Flirtual.Vault.start_link() do
        {:ok, pid} -> pid
        {:error, {:already_started, _pid}} -> nil
      end

    from(connection in "connections",
      where: not is_nil(connection.access_token) or not is_nil(connection.refresh_token),
      select: %{
        id: type(connection.id, Ecto.UUID),
        access_token: connection.access_token,
        refresh_token: connection.refresh_token
      }
    )
    |> repo().all()
    |> Enum.each(fn %{id: id} = tokens ->
      Flirtual.Connections.Connection
      |> Ash.get!(Flirtual.LegacyShortUUID.encode!(id), authorize?: false)
      |> Ash.update!(Map.take(tokens, [:access_token, :refresh_token]),
        action: :reauthorize,
        authorize?: false
      )

      from(connection in "connections",
        where: connection.id == type(^id, Ecto.UUID)
      )
      |> repo().update_all(set: [access_token: nil, refresh_token: nil])
    end)

    if vault, do: GenServer.stop(vault)
  end

  defp install_ash_functions do
    execute("""
    CREATE OR REPLACE FUNCTION ash_elixir_or(left BOOLEAN, in right ANYCOMPATIBLE, out f1 ANYCOMPATIBLE)
    AS $$ SELECT COALESCE(NULLIF($1, FALSE), $2) $$
    LANGUAGE SQL
    SET search_path = ''
    IMMUTABLE;
    """)

    execute("""
    CREATE OR REPLACE FUNCTION ash_elixir_or(left ANYCOMPATIBLE, in right ANYCOMPATIBLE, out f1 ANYCOMPATIBLE)
    AS $$ SELECT COALESCE($1, $2) $$
    LANGUAGE SQL
    SET search_path = ''
    IMMUTABLE;
    """)

    execute("""
    CREATE OR REPLACE FUNCTION ash_elixir_and(left BOOLEAN, in right ANYCOMPATIBLE, out f1 ANYCOMPATIBLE) AS $$
      SELECT CASE
        WHEN $1 IS TRUE THEN $2
        ELSE $1
      END $$
    LANGUAGE SQL
    SET search_path = ''
    IMMUTABLE;
    """)

    execute("""
    CREATE OR REPLACE FUNCTION ash_elixir_and(left ANYCOMPATIBLE, in right ANYCOMPATIBLE, out f1 ANYCOMPATIBLE) AS $$
      SELECT CASE
        WHEN $1 IS NOT NULL THEN $2
        ELSE $1
      END $$
    LANGUAGE SQL
    SET search_path = ''
    IMMUTABLE;
    """)

    execute("""
    CREATE OR REPLACE FUNCTION ash_trim_whitespace(arr text[])
    RETURNS text[] AS $$
    DECLARE
        start_index INT = 1;
        end_index INT = array_length(arr, 1);
    BEGIN
        WHILE start_index <= end_index AND arr[start_index] = '' LOOP
            start_index := start_index + 1;
        END LOOP;

        WHILE end_index >= start_index AND arr[end_index] = '' LOOP
            end_index := end_index - 1;
        END LOOP;

        IF start_index > end_index THEN
            RETURN ARRAY[]::text[];
        ELSE
            RETURN arr[start_index : end_index];
        END IF;
    END; $$
    LANGUAGE plpgsql
    SET search_path = ''
    IMMUTABLE;
    """)

    execute("""
    CREATE OR REPLACE FUNCTION ash_raise_error(json_data jsonb)
    RETURNS BOOLEAN AS $$
    BEGIN
        -- Raise an error with the provided JSON data.
        -- The JSON object is converted to text for inclusion in the error message.
        RAISE EXCEPTION 'ash_error: %', json_data::text;
        RETURN NULL;
    END;
    $$ LANGUAGE plpgsql
    STABLE
    SET search_path = '';
    """)

    execute("""
    CREATE OR REPLACE FUNCTION ash_raise_error(json_data jsonb, type_signal ANYCOMPATIBLE)
    RETURNS ANYCOMPATIBLE AS $$
    BEGIN
        -- Raise an error with the provided JSON data.
        -- The JSON object is converted to text for inclusion in the error message.
        RAISE EXCEPTION 'ash_error: %', json_data::text;
        RETURN NULL;
    END;
    $$ LANGUAGE plpgsql
    STABLE
    SET search_path = '';
    """)

    execute("""
    CREATE OR REPLACE FUNCTION ash_required(value ANYCOMPATIBLE, payload jsonb)
    RETURNS ANYCOMPATIBLE AS $$
    BEGIN
      IF value IS NULL THEN
        RAISE EXCEPTION 'ash_error: %', payload::text;
      END IF;

      RETURN value;
    END;
    $$ LANGUAGE plpgsql
    STABLE
    SET search_path = '';
    """)

    execute("""
    CREATE OR REPLACE FUNCTION uuid_generate_v7()
    RETURNS UUID
    AS $$
    DECLARE
      timestamp    TIMESTAMPTZ;
      microseconds INT;
    BEGIN
      timestamp    = clock_timestamp();
      microseconds = (cast(extract(microseconds FROM timestamp)::INT - (floor(extract(milliseconds FROM timestamp))::INT * 1000) AS DOUBLE PRECISION) * 4.096)::INT;

      RETURN encode(
        set_byte(
          set_byte(
            overlay(uuid_send(gen_random_uuid()) placing substring(int8send(floor(extract(epoch FROM timestamp) * 1000)::BIGINT) FROM 3) FROM 1 FOR 6
          ),
          6, (b'0111' || (microseconds >> 8)::bit(4))::bit(8)::int
        ),
        7, microseconds::bit(8)::int
      ),
      'hex')::UUID;
    END
    $$
    LANGUAGE PLPGSQL
    SET search_path = ''
    VOLATILE;
    """)
  end
end
