defmodule Flirtual.Accounts.Changes.EndOtherSessions do
  @moduledoc """
  Signs the user out everywhere but the session the change came from, named by the action's
  `session` context. Without one, as from a console, it signs them out everywhere.
  """
  use Ash.Resource.Change

  alias Flirtual.Accounts.Sessions

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn changeset, record ->
      :ok = Sessions.finish_others(record.id, session_id(changeset.context[:session]))
      {:ok, record}
    end)
  end

  defp session_id(%{id: id}), do: id
  defp session_id(nil), do: nil
end
