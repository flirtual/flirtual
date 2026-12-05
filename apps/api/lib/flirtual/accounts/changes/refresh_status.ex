defmodule Flirtual.Accounts.Changes.RefreshStatus do
  @moduledoc """
  Recomputes the user's status (`Flirtual.User.update_status/1`) once their change is written,
  in the same transaction, since whether they're visible depends on it.
  """
  use Ash.Resource.Change

  alias Flirtual.{User, Users}

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, record ->
      with {:ok, user} <- record.id |> Users.get() |> User.update_status() do
        {:ok, %{record | status: user.status, updated_at: user.updated_at}}
      end
    end)
  end
end
