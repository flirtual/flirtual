defmodule Flirtual.Matchmaking.LikesAndPasses.NotifyMatch do
  @moduledoc """
  After a match: opens the conversation and tells the person who was liked back, by email and
  push as they've chosen. Runs in a job, since both call other services.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.{Accounts, Matchmaking}

  @impl true
  def run(input, _opts, _context) do
    %{user_id: user_id, target_id: target_id, kind: kind} = input.arguments.signal

    with %{} = user <- Accounts.get_user!(user_id, authorize?: false, not_found_error?: false),
         %{} = target <- Accounts.get_user!(target_id, authorize?: false, not_found_error?: false),
         {:ok, _} <- Matchmaking.create_match_conversation(user, target, kind) do
      Matchmaking.deliver_match_notification(target, user, kind)
    else
      nil -> :ok
      {:error, reason} -> {:error, reason}
    end
  end
end
