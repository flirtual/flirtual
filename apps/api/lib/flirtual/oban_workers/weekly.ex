defmodule Flirtual.ObanWorkers.Weekly do
  use Oban.Worker, unique: [period: 60 * 60 * 24 * 6]

  require Ash.Query

  alias Flirtual.Accounts.User
  alias Flirtual.Matchmaking.LikesAndPasses.Received

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    enabled = Application.get_env(:flirtual, Flirtual.ObanWorkers)[:enabled_cron_tasks]

    if :like_digest in enabled, do: like_digest()

    :ok
  end

  defp like_digest do
    cutoff = DateTime.utc_now() |> DateTime.add(-7, :day)

    User
    |> Ash.Query.filter(
      status == :visible and not is_nil(email_confirmed_at) and is_nil(exact_banned_at) and
        is_nil(deactivated_at) and
        (preferences.email_notifications.likes or
           (preferences.push_notifications.likes and (apns_tokens != [] or fcm_tokens != []))) and
        exists(likes_received, created_at >= ^cutoff and ^Received.waiting())
    )
    |> Ash.Query.select([:id])
    |> Ash.read!(authorize?: false, timeout: :timer.minutes(2))
    |> Enum.with_index()
    |> Enum.each(fn {%User{id: user_id}, index} ->
      %{
        "user_id" => user_id,
        "cutoff" => cutoff
      }
      |> Flirtual.ObanWorkers.LikeDigest.new(schedule_in: index)
      |> Oban.insert()
    end)
  end
end
