defmodule Flirtual.Moderation.Changes.Deliver do
  use Ash.Resource.Change

  alias Flirtual.Moderation.Announcements

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, standing ->
      with :ok <- standing |> Ash.Resource.get_metadata(:event) |> Announcements.deliver(),
           do: {:ok, standing}
    end)
  end
end
