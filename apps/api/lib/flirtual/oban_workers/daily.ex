defmodule Flirtual.ObanWorkers.Daily do
  use Oban.Worker, unique: [period: 60 * 60 * 20]

  import Ecto.Query

  alias Flirtual.{Connection, Discord, Entitlement, Repo, User, Users}
  alias Flirtual.ObanWorkers.Reconcile
  alias Flirtual.ObanWorkers.RefreshConnection
  alias Flirtual.User.{Email, Login, Push, Session, SessionTransfer}

  @reminders [
    {670, :reminder_670},
    {700, :reminder_700},
    {723, :reminder_723}
  ]

  # Review accounts are exempt from pruning.
  @never_prune_tags ["review"]

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    enabled = Application.get_env(:flirtual, Flirtual.ObanWorkers)[:enabled_cron_tasks]

    if :prune_banned in enabled, do: prune_banned()
    if :prune_inactive in enabled, do: prune_inactive()
    if :prune_banned in enabled or :prune_inactive in enabled, do: prune_deleted()
    if :prune_sessions in enabled, do: prune_sessions()
    if :reconcile_entitlements in enabled, do: reconcile_entitlements()
    if :refresh_connections in enabled, do: refresh_connections()

    :ok
  end

  # Update Discord usernames.
  defp refresh_connections do
    if Discord.bot_token?() do
      Connection
      |> where([connection], connection.type == :discord)
      |> select([connection], connection.id)
      |> Repo.all()
      |> Enum.chunk_every(RefreshConnection.batch_size())
      |> Enum.each(&RefreshConnection.enqueue/1)
    end
  end

  # Check entitlements webhooks and the scheduled lapse reconcile can miss:
  # lifetime refunds, subs near their lapse, subs with a pending payment, and
  # rows never reconciled.
  #
  # Spread over a window to avoid Chargebee rate limits.
  @reconcile_window 20 * 60 * 60

  defp reconcile_entitlements do
    now = DateTime.utc_now()

    user_ids =
      Entitlement
      |> where(
        [entitlement],
        entitlement.store not in [:promotional, :stripe] and entitlement.kind != :consumable
      )
      |> where(
        [entitlement],
        is_nil(entitlement.entitled_until) or
          is_nil(entitlement.reconciled_at) or
          entitlement.renewal_pending or
          entitlement.entitled_until > ^DateTime.add(now, -2, :day)
      )
      |> distinct(true)
      |> select([entitlement], entitlement.user_id)
      |> Repo.all()

    spacing = max(div(@reconcile_window, max(length(user_ids), 1)), 1)

    user_ids
    |> Enum.with_index()
    |> Enum.each(fn {user_id, index} -> Reconcile.enqueue_in(user_id, index * spacing) end)
  end

  defp prune_banned do
    cutoff = DateTime.add(DateTime.utc_now(), -30, :day)

    User
    |> where([user], not is_nil(user.banned_at) and user.banned_at < ^cutoff)
    |> prune()
  end

  defp prune(query) do
    now = DateTime.utc_now()

    query
    |> where([user], is_nil(user.deleted_at))
    |> select([user], {user.id, not is_nil(user.retained_until) and user.retained_until > ^now})
    |> Repo.all()
    |> Enum.each(fn
      {user_id, false} -> queue_deletion(user_id)
      {user_id, true} -> defer_deletion(user_id)
    end)
  end

  defp defer_deletion(user_id) do
    case User.get(user_id) do
      %User{} = user -> Users.defer_deletion(user)
      nil -> :ok
    end
  end

  defp prune_deleted do
    now = DateTime.utc_now()

    User
    |> where([user], not is_nil(user.deleted_at))
    |> where([user], is_nil(user.retained_until) or user.retained_until <= ^now)
    |> select([user], user.id)
    |> Repo.all()
    |> Enum.each(&queue_deletion/1)
  end

  defp prune_inactive do
    now = DateTime.utc_now()

    # Reminders 60, 30, 7 days before deletion
    for {days, tag} <- Enum.reverse(@reminders) do
      tags_gte =
        User.reminder_tags()
        |> Enum.drop_while(&(&1 != tag))
        |> Enum.map(&to_string/1)

      user_ids =
        from(user in User,
          where: user.active_at <= ^DateTime.add(now, -days, :day),
          where: user.active_at > ^DateTime.add(now, -730, :day),
          where: is_nil(user.banned_at) and is_nil(user.deleted_at),
          where: not is_nil(user.email_confirmed_at) or not is_nil(user.phone_confirmed_at),
          where: not fragment("? && ?::citext[]", user.tags, ^tags_gte),
          where: not fragment("? && ?::citext[]", user.tags, ^@never_prune_tags),
          select: user.id
        )
        |> Repo.all()

      if user_ids != [] do
        tag_str = to_string(tag)

        from(user in User,
          where: user.id in ^user_ids,
          update: [
            set: [
              tags:
                fragment(
                  "array_append(array_remove(array_remove(array_remove(?, ?), ?), ?), ?)",
                  user.tags,
                  "reminder_670",
                  "reminder_700",
                  "reminder_723",
                  ^tag_str
                )
            ]
          ]
        )
        |> Repo.update_all([])

        queue_reminders(user_ids, days)
      end
    end

    # Account deletion at 730 days inactive
    deletion_cutoff = DateTime.add(now, -730, :day)

    from(user in User,
      where: is_nil(user.banned_at),
      where: user.active_at <= ^deletion_cutoff,
      where: not fragment("? && ?::citext[]", user.tags, ^@never_prune_tags)
    )
    |> prune()
  end

  defp prune_sessions do
    now = DateTime.utc_now()
    absolute_expire_at = DateTime.add(now, -Session.max_age(:absolute), :second)
    login_prune_at = DateTime.add(now, -30, :day)

    Session
    |> where(
      [session],
      session.expire_at <= ^now or session.created_at <= ^absolute_expire_at
    )
    |> Repo.delete_all()

    SessionTransfer.delete_expired()

    Login
    |> where(
      [login],
      is_nil(login.session_id) and login.created_at <= ^login_prune_at
    )
    |> where(
      [login],
      is_nil(login.user_id) or
        login.user_id not in subquery(
          from(user in User, where: user.retained_until > ^now, select: user.id)
        )
    )
    |> Repo.delete_all()
  end

  defp queue_reminders(user_ids, days) do
    User
    |> where([u], u.id in ^user_ids)
    |> preload(^User.default_assoc())
    |> Repo.all()
    |> Enum.each(fn user ->
      Email.deliver(user, :deletion_reminder, days: days)
      Push.deliver(user, :deletion_reminder, days: days)
    end)
  end

  defp queue_deletion(user_id) do
    %{"user_id" => user_id}
    |> Flirtual.ObanWorkers.PruneAccount.new()
    |> Oban.insert()
  end
end
