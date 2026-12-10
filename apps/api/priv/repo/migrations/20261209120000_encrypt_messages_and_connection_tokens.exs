defmodule Flirtual.Repo.Migrations.EncryptMessagesAndConnectionTokens do
  use Ecto.Migration

  def up do
    execute("SET LOCAL lock_timeout = '5s'")

    execute("ALTER TABLE messages ALTER COLUMN text TYPE bytea USING convert_to(text, 'UTF8')")

    execute("""
    ALTER TABLE connections
      ALTER COLUMN access_token TYPE bytea USING convert_to(access_token, 'UTF8'),
      ALTER COLUMN refresh_token TYPE bytea USING convert_to(refresh_token, 'UTF8')
    """)

    execute("""
    UPDATE oban_jobs SET args = args - 'access_token' - 'refresh_token'
    WHERE worker = 'Flirtual.ObanWorkers.RevokeConnection'
      AND state IN ('completed', 'discarded', 'cancelled')
    """)

    flush()

    repo().insert!(Flirtual.ObanWorkers.Reencrypt.new(%{}, schedule_in: {30, :minutes}))
  end
end
