defmodule Flirtual.Profiles.Changes.SetTimezone do
  @moduledoc "Stores the `timezone` argument when it's given; null clears it."
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    case Ash.Changeset.fetch_argument(changeset, :timezone) do
      {:ok, timezone} -> Ash.Changeset.change_attribute(changeset, :stored_timezone, timezone)
      :error -> changeset
    end
  end
end
