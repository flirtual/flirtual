defmodule Flirtual.Repo.Migrations.WarnShadowbanDisabled do
  use Ecto.Migration

  def up do
    drop constraint(:users, :disabled_until_acknowledged_requires_warning)

    execute("""
    UPDATE users
    SET warn_shadowbanned_at = coalesce(
      (
        SELECT max(created_at)
        FROM moderation_events
        WHERE user_id = users.id
          AND type = 'warned'
          AND acknowledged_at IS NULL
          AND revoked_at IS NULL
          AND NOT details ? 'discord_message_id'
      ),
      timezone('UTC', now())
    )
    WHERE disabled_until_acknowledged
      AND moderator_message IS NOT NULL
      AND warn_shadowbanned_at IS NULL
    """)
  end
end
