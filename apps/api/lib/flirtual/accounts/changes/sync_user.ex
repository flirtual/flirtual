defmodule Flirtual.Accounts.Changes.SyncUser do
  @moduledoc """
  Enqueues the jobs that copy a changed user to the search index, Listmonk, TalkJS and the
  rest (`Flirtual.ObanWorkers.update_user/2`), in the action's transaction, so they run only
  once it commits. `user_id` names the attribute holding the user's id; `to` limits the jobs.

  This stands in for the `user_changed` signal's listeners until they exist.
  """
  use Ash.Resource.Change

  alias Flirtual.ObanWorkers

  @impl true
  def init(options) do
    if is_atom(options[:user_id]),
      do: {:ok, options},
      else: {:error, "user_id must name the attribute holding the user's id"}
  end

  @impl true
  def change(changeset, options, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, record ->
      user_id = Map.fetch!(record, options[:user_id])

      result =
        case options[:to] do
          nil -> ObanWorkers.update_user(user_id)
          workers -> ObanWorkers.update_user(user_id, workers)
        end

      with {:ok, _} <- result, do: {:ok, record}
    end)
  end

  @impl true
  def atomic(changeset, options, context), do: {:ok, change(changeset, options, context)}
end
