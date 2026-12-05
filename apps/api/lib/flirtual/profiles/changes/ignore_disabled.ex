defmodule Flirtual.Profiles.Changes.IgnoreDisabled do
  @moduledoc """
  Drops changes to fields whose feature is off. They're ignored rather than refused, because
  forms still send back the values they loaded.
  """
  use Ash.Resource.Change

  alias Flirtual.Features

  @fields_by_feature [
    vr_tags?: [:games, :platforms],
    playlists?: [:playlist],
    timezones?: [:stored_timezone],
    custom_interests?: [:custom_interests]
  ]

  @impl true
  def change(changeset, _options, _context) do
    for {feature, fields} <- @fields_by_feature,
        not apply(Features, feature, []),
        reduce: changeset do
      changeset -> Enum.reduce(fields, changeset, &Ash.Changeset.clear_change(&2, &1))
    end
  end
end
