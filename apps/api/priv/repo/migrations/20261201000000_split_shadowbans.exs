defmodule Flirtual.Repo.Migrations.SplitShadowbans do
  use Ecto.Migration

  def up do
    alter table(:users) do
      add(:auto_shadowbanned_at, :utc_datetime)
      add(:warn_shadowbanned_at, :utc_datetime)
    end

    create constraint(:users, :warn_shadowbanned_at_requires_warning,
             check: "warn_shadowbanned_at is null or moderator_message is not null"
           )

    execute("""
    WITH unresolved AS (
      SELECT target_id, count(*) AS count
      FROM reports
      WHERE reviewed_at IS NULL
      GROUP BY target_id
    ),
    warned AS (
      SELECT user_id, max(created_at) AS created_at
      FROM moderation_events
      WHERE type = 'warned'
        AND acknowledged_at IS NULL
        AND revoked_at IS NULL
        AND (details->>'shadowbanned')::boolean
        AND NOT details ? 'discord_message_id'
      GROUP BY user_id
    )
    UPDATE users
    SET warn_shadowbanned_at = coalesce(warned.created_at, users.shadowbanned_at)
    FROM users AS target
    LEFT JOIN unresolved ON unresolved.target_id = target.id
    LEFT JOIN warned ON warned.user_id = target.id
    WHERE users.id = target.id
      AND target.moderator_message IS NOT NULL
      AND (
        warned.user_id IS NOT NULL
        OR (target.shadowbanned_at IS NOT NULL AND coalesce(unresolved.count, 0) < 2)
      )
    """)

    execute("""
    UPDATE users
    SET auto_shadowbanned_at = shadowbanned_at
    WHERE shadowbanned_at IS NOT NULL
      AND (
        warn_shadowbanned_at IS NULL
        OR (SELECT count(*) FROM reports WHERE target_id = users.id AND reviewed_at IS NULL) >= 2
      )
    """)
  end
end
