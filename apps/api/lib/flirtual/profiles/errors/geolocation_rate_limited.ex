defmodule Flirtual.Profiles.Errors.GeolocationRateLimited do
  @moduledoc "A profile's location changed too often this week."
  @derive {AshRest.ToRestError,
           status: 429, code: "geolocation_rate_limit", fields: [:longitude, :latitude]}
  use Splode.Error, fields: [], class: :invalid

  def message(_), do: "Location can only change three times a week"
end
