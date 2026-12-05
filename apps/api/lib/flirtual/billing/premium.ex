defmodule Flirtual.Billing.Premium do
  @moduledoc """
  What starting and ending Premium changes outside billing: today's matchmaking limits, and the
  Premium-only profile settings, in the caller's transaction.
  """
  require Ash.Query

  alias Flirtual.Matchmaking.Queue
  alias Flirtual.Profiles

  @doc "Lifts today's like and pass limits."
  def started(user_id) do
    Queue
    |> Ash.Query.filter(profile_id == ^user_id)
    |> Ash.bulk_update(:set, %{likes_count: 0, passes_count: 0, reset_at: nil},
      authorize?: false,
      strategy: [:atomic, :stream],
      return_errors?: true
    )
    |> case do
      %Ash.BulkResult{status: :success} -> :ok
      %Ash.BulkResult{errors: errors} -> {:error, errors}
    end
  end

  @doc "Puts custom weights and profile colours back to their defaults."
  def ended(user_id) do
    with {:ok, profile} <- Profiles.get_profile(user_id, authorize?: false),
         {:ok, _} <- Profiles.reset_premium_settings(profile, authorize?: false) do
      :ok
    end
  end
end
