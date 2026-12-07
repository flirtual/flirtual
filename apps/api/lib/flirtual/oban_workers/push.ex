defmodule Flirtual.ObanWorkers.Push do
  use Oban.Worker,
    queue: :notifications,
    priority: 1,
    unique: [period: :infinity, states: :incomplete]

  alias Flirtual.{Accounts, PushNotification}
  alias Flirtual.Accounts.User

  @impl Oban.Worker
  def perform(%Oban.Job{
        args:
          %{
            "user_id" => user_id,
            "title" => title,
            "message" => message,
            "url" => url
          } = args,
        scheduled_at: scheduled_at
      }) do
    case Accounts.get_user!(user_id,
           load: [preferences: :push_notifications],
           authorize?: false,
           not_found_error?: false
         ) do
      nil ->
        {:cancel, "deleted"}

      %User{banned_at: banned} when not is_nil(banned) ->
        {:cancel, "banned"}

      %User{deactivated_at: deactivated} when not is_nil(deactivated) ->
        {:cancel, "deactivated"}

      %User{} = user ->
        is_daily_profiles_ready_notification? =
          Map.get(args, "daily_profiles_ready_notification", false)

        is_reminder_notification? = Map.get(args, "reminder") == "true"

        cond do
          is_daily_profiles_ready_notification? and is_struct(user.exact_active_at, DateTime) and
              DateTime.after?(user.exact_active_at, DateTime.add(scheduled_at, -7 * 60 * 60)) ->
            {:cancel, "seen"}

          is_reminder_notification? and not user.preferences.push_notifications.reminders ->
            :ok

          true ->
            PushNotification.send(user, title, message, url)
        end
    end
  end
end
