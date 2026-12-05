defmodule Flirtual.Accounts.Changes.EndOtherSessions do
  @moduledoc """
  Signs the user out everywhere but the session the change came from, named by the action's
  `session_id` context. Without one, as from a console, it signs them out everywhere.
  """
  use Ash.Resource.Change

  import Ecto.Query, only: [where: 2, where: 3]
  import Ash.Expr, only: []

  alias Flirtual.User.Session

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn changeset, record ->
      Session
      |> where(user_id: ^record.id)
      |> except_session(changeset.context[:session_id])
      |> Session.delete_all()

      {:ok, record}
    end)
  end

  defp except_session(query, nil), do: query
  defp except_session(query, session_id), do: where(query, [session], session.id != ^session_id)
end
