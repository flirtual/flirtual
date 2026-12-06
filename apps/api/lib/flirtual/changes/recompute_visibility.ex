defmodule Flirtual.Changes.RecomputeVisibility do
  @moduledoc """
  Recomputes a user's status (registered, onboarded, finished profile, visible) once a change
  that decides it is written, in the same transaction. `owner` names the attribute holding the
  user's id (`:user_id` by default). A user answering for themselves carries the new status.
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, options, _context) do
    owner = Keyword.get(options, :owner, :user_id)

    Ash.Changeset.after_action(changeset, fn _changeset, record ->
      with {:ok, user} <-
             record |> Map.fetch!(owner) |> Flirtual.Users.get() |> Flirtual.User.update_status() do
        {:ok, with_status(record, user)}
      end
    end)
  end

  @impl true
  def atomic(changeset, options, context), do: {:ok, change(changeset, options, context)}

  defp with_status(%Flirtual.Accounts.User{} = record, user),
    do: %{record | status: user.status, updated_at: user.updated_at}

  defp with_status(record, _user), do: record
end
