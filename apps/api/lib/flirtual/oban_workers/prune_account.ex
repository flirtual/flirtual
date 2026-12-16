defmodule Flirtual.ObanWorkers.PruneAccount do
  use Oban.Worker, priority: 1, unique: [period: 60 * 60 * 20]

  alias Flirtual.Accounts.User

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"user_id" => user_id}}) do
    case Ash.get(User, user_id, authorize?: false, not_found_error?: false) do
      {:ok, %User{} = user} ->
        if User.retained?(user),
          do: {:cancel, :retained},
          else: Ash.destroy(user, action: :destroy, authorize?: false)

      {:ok, nil} ->
        :ok
    end
  end
end
