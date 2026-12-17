defmodule Flirtual.ObanWorkers.Daily do
  use Oban.Worker, unique: [period: 60 * 60 * 20]

  require Ash.Query
  require Logger

  alias Flirtual.Accounts.{Email, LegacySession, Login, Push, User}
  alias Flirtual.Billing.Customer
  alias Flirtual.Connections.Connection
  alias Flirtual.Discord
  alias Flirtual.ObanWorkers.RefreshConnection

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
    if :refresh_connections in enabled, do: refresh_connections()
    if :reconcile_entitlements in enabled, do: reconcile_entitlements()

    :ok
  end

  @reconcile_window 20 * 60 * 60

  defp reconcile_entitlements do
    customers =
      Customer
      |> Ash.Query.do_filter(AshOban.Info.oban_trigger(Customer, :reconcile_daily).where)
      |> Ash.Query.select([:id])
      |> Ash.read!(authorize?: false)

    spacing = max(div(@reconcile_window, max(length(customers), 1)), 1)

    customers
    |> Enum.with_index()
    |> Enum.each(fn {customer, index} ->
      AshOban.run_trigger(customer, :reconcile_daily, schedule_in: index * spacing)
    end)
  end

  # Update Discord usernames.
  defp refresh_connections do
    if Discord.bot_token?() do
      Connection
      |> Ash.Query.filter(type == :discord)
      |> Ash.Query.select([:id])
      |> Ash.read!(authorize?: false)
      |> Enum.map(& &1.id)
      |> Enum.chunk_every(RefreshConnection.batch_size())
      |> Enum.each(&RefreshConnection.enqueue/1)
    end
  end

  defp prune_banned do
    cutoff = DateTime.add(DateTime.utc_now(), -30, :day)

    User
    |> Ash.Query.filter(exact_banned_at < ^cutoff)
    |> prune()
  end

  # A retained account is only hidden until its retention ends, when `prune_deleted` erases it.
  defp prune(query) do
    query
    |> Ash.Query.filter(is_nil(deleted_at))
    |> Ash.read!(authorize?: false)
    |> Enum.each(fn user ->
      if User.retained?(user),
        do: defer_deletion(user),
        else: queue_deletion(user.id)
    end)
  end

  defp defer_deletion(user) do
    case Ash.update(user, %{}, action: :defer_deletion, authorize?: false) do
      {:ok, _} -> :ok
      {:error, error} -> Logger.error("Deferring #{user.id}'s deletion failed: #{inspect(error)}")
    end
  end

  defp prune_deleted do
    User
    |> Ash.Query.filter(
      not is_nil(deleted_at) and (is_nil(retained_until) or retained_until <= now())
    )
    |> ids()
    |> Enum.each(&queue_deletion/1)
  end

  defp prune_inactive do
    now = DateTime.utc_now()

    # Reminders 60, 30, 7 days before deletion
    for {days, tag} <- Enum.reverse(@reminders) do
      # This reminder, or a later one, was already sent.
      sent = Enum.drop_while(User.reminder_tags(), &(&1 != tag))

      user_ids =
        User
        |> Ash.Query.filter(
          exact_active_at <= ^DateTime.add(now, -days, :day) and
            exact_active_at > ^DateTime.add(now, -730, :day) and is_nil(exact_banned_at) and
            is_nil(deleted_at) and
            (not is_nil(email_confirmed_at) or not is_nil(phone_confirmed_at)) and
            not fragment("?::citext[] && ?::citext[]", tags, ^Enum.map(sent, &to_string/1)) and
            not fragment("?::citext[] && ?::citext[]", tags, ^@never_prune_tags)
        )
        |> ids()

      if user_ids != [] do
        User
        |> Ash.Query.filter(id in ^user_ids)
        |> Ash.bulk_update!(:record_deletion_reminder, %{tag: tag},
          strategy: :atomic,
          authorize?: false
        )

        queue_reminders(user_ids, days)
      end
    end

    # Account deletion at 730 days inactive
    deletion_cutoff = DateTime.add(now, -730, :day)

    User
    |> Ash.Query.filter(
      is_nil(exact_banned_at) and exact_active_at <= ^deletion_cutoff and
        not fragment("?::citext[] && ?::citext[]", tags, ^@never_prune_tags)
    )
    |> prune()
  end

  defp prune_sessions do
    login_prune_at = DateTime.add(DateTime.utc_now(), -30, :day)

    LegacySession
    |> Ash.Query.for_read(:expired)
    |> Ash.bulk_destroy!(:destroy, %{}, strategy: :atomic, authorize?: false)

    Login
    |> Ash.Query.filter(
      created_at <= ^login_prune_at and
        (is_nil(user.retained_until) or user.retained_until <= now())
    )
    |> Ash.bulk_destroy!(:destroy, %{}, strategy: :atomic, authorize?: false)
  end

  defp ids(query) do
    query
    |> Ash.Query.select([:id])
    |> Ash.read!(authorize?: false)
    |> Enum.map(& &1.id)
  end

  defp queue_reminders(user_ids, days) do
    User
    |> Ash.Query.filter(id in ^user_ids)
    |> Ash.read!(authorize?: false)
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
