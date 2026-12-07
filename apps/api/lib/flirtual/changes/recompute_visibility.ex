defmodule Flirtual.Changes.RecomputeVisibility do
  @moduledoc """
  Recomputes a user's status (registered, onboarded, finished profile, visible) once a change
  that decides it is written, in the same transaction. `owner` names the attribute holding the
  user's id (`:user_id` by default). A user answering for themselves carries the new status.
  """
  use Ash.Resource.Change

  alias Flirtual.Accounts

  @impl true
  def change(changeset, options, _context) do
    owner = Keyword.get(options, :owner, :user_id)

    Ash.Changeset.after_action(changeset, fn _changeset, record ->
      with {:ok, user} <- record |> Map.fetch!(owner) |> recompute(),
           do: {:ok, with_status(record, user)}
    end)
  end

  @impl true
  def atomic(changeset, options, context), do: {:ok, change(changeset, options, context)}

  # Read again in the transaction: the change that called for it has just been written.
  defp recompute(user_id) do
    user_id
    |> Accounts.get_user!(authorize?: false)
    |> Accounts.recompute_status()
  end

  defp with_status(%Accounts.User{} = record, user),
    do: %{record | status: user.status, updated_at: user.updated_at}

  defp with_status(record, _user), do: record
end
