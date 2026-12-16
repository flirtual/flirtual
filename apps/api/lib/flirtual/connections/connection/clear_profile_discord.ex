defmodule Flirtual.Connections.Connection.ClearProfileDiscord do
  @moduledoc """
  Linking Discord replaces the username a profile used to type in by hand, so it is cleared.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.Profiles.Profile

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, connection ->
      if connection.type == :discord do
        Profile
        |> Ash.Query.filter(user_id == ^connection.user_id)
        |> Ash.bulk_update!(:clear_discord, %{}, strategy: :atomic, authorize?: false)
      end

      {:ok, connection}
    end)
  end
end
