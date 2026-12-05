defmodule Flirtual.Matchmaking.Prospect.Skip do
  @moduledoc """
  Drops someone from the actor's queues once the actor can no longer see them, as when they've
  been hidden or deleted since the queue was computed. Someone still visible stays.
  """
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Flirtual.Accounts.User
  alias Flirtual.Matchmaking.{Prospect, Refused}

  @impl true
  def run(input, _opts, %{actor: actor}) do
    target_id = input.arguments.target_id

    if visible?(target_id, actor) do
      {:error, Refused.exception(code: :prospect_visible)}
    else
      Prospect
      |> Ash.Query.filter(profile_id == ^actor.id and target_id == ^target_id)
      |> Ash.bulk_destroy!(:destroy, %{}, strategy: :atomic, authorize?: false)

      :ok
    end
  end

  defp visible?(target_id, actor) do
    case Ash.get(User, target_id, actor: actor, error?: false) do
      {:ok, %User{}} -> true
      _ -> false
    end
  end
end
