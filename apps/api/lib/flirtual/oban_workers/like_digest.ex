defmodule Flirtual.ObanWorkers.LikeDigest do
  @six_days 60 * 60 * 24 * 6
  use Oban.Worker, priority: 1, unique: [period: @six_days, keys: [:user_id]]

  require Ash.Query

  alias Flirtual.Accounts
  alias Flirtual.Accounts.{Email, Push, User}
  alias Flirtual.Matchmaking.LikesAndPasses

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"user_id" => user_id, "cutoff" => cutoff}}) do
    with %User{banned_at: nil, deactivated_at: nil} = user <-
           Accounts.get_actor!(user_id,
             load: [preferences: [:email_notifications, :push_notifications]]
           ),
         [_ | _] = likes <- likes(user, cutoff) do
      if user.preferences.email_notifications.likes,
        do: Email.deliver(user, :like_digest, likes: likes)

      if user.preferences.push_notifications.likes and
           (user.apns_tokens != [] or user.fcm_tokens != []),
         do: Push.deliver(user, :like_digest, like_count: length(likes))
    end

    :ok
  end

  # Who liked them since the cutoff and is still waiting on an answer, newest first. Read for
  # them, not as them: the list itself is Premium's, but the digest goes to everyone.
  defp likes(user, cutoff) do
    LikesAndPasses
    |> Ash.Query.for_read(:received, %{}, actor: user)
    |> Ash.Query.filter(created_at >= ^cutoff)
    |> Ash.read!(authorize?: false)
    |> Enum.map(& &1.profile_id)
    |> Enum.uniq()
  end
end
