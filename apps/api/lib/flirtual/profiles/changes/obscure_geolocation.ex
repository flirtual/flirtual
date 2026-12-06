defmodule Flirtual.Profiles.Changes.ObscureGeolocation do
  @moduledoc """
  Stores a location 5 to 15 km from the one given, in a random direction, so the stored point
  never pins someone down. No location clears it.
  """
  use Ash.Resource.Change

  @km_per_degree 111.0

  @impl true
  def change(changeset, _options, _context) do
    longitude = Ash.Changeset.get_argument(changeset, :longitude)
    latitude = Ash.Changeset.get_argument(changeset, :latitude)

    cond do
      is_nil(longitude) and is_nil(latitude) ->
        Ash.Changeset.force_change_attributes(changeset, longitude: nil, latitude: nil)

      is_nil(longitude) or is_nil(latitude) ->
        Ash.Changeset.add_error(changeset,
          field: if(is_nil(longitude), do: :longitude, else: :latitude),
          message: "is required with the other coordinate"
        )

      true ->
        Ash.Changeset.before_action(changeset, &fuzz(&1, longitude, latitude))
    end
  end

  defp fuzz(changeset, longitude, latitude) do
    distance = 5 + :rand.uniform() * 10
    angle = :rand.uniform() * 2 * :math.pi()
    latitude_offset = distance / @km_per_degree * :math.cos(angle)

    longitude_offset =
      distance / (@km_per_degree * :math.cos(latitude * :math.pi() / 180)) *
        :math.sin(angle)

    Ash.Changeset.force_change_attributes(changeset,
      longitude: longitude + longitude_offset,
      latitude: latitude + latitude_offset
    )
  end
end
