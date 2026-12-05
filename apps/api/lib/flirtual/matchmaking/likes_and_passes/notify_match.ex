defmodule Flirtual.Matchmaking.LikesAndPasses.NotifyMatch do
  @moduledoc """
  After a match: opens the conversation and tells the person who was liked back, by email and
  push as they've chosen. Runs in a job, since both call other services.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.{Matchmaking, Users}

  @impl true
  def run(input, _opts, _context) do
    %{user_id: user_id, target_id: target_id, kind: kind} = input.arguments.signal

    with %{} = user <- Users.get(user_id),
         %{} = target <- Users.get(target_id),
         {:ok, _} <- Matchmaking.create_match_conversation(user, target, kind) do
      Matchmaking.deliver_match_notification(target, user, kind)
    else
      nil -> :ok
      {:error, reason} -> {:error, reason}
    end
  end
end
