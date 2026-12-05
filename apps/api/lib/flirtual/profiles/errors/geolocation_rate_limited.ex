defmodule Flirtual.Profiles.Errors.GeolocationRateLimited do
  @moduledoc "A profile's location changed too often this week."
  use Splode.Error, fields: [], class: :invalid

  def message(_), do: "Location can only change three times a week"
end

defimpl AshRest.ToRestError, for: Flirtual.Profiles.Errors.GeolocationRateLimited do
  def to_rest_error(error) do
    %AshRest.Error{
      status: 429,
      code: "geolocation_rate_limit",
      message: Exception.message(error),
      fields: [:longitude, :latitude]
    }
  end
end
