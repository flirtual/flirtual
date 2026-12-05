defmodule Flirtual.Connections.Connection.ClearProfileDiscord do
  @moduledoc """
  Linking Discord replaces the username a profile used to type in by hand, so it is cleared.
  """
  use Ash.Resource.Change

  import Ecto.Query

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, connection ->
      if connection.type == :discord do
        from(profile in Flirtual.User.Profile, where: profile.user_id == ^connection.user_id)
        |> Flirtual.Repo.update_all(set: [discord: nil])
      end

      {:ok, connection}
    end)
  end
end
