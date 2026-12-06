defmodule Flirtual.Profiles.Separation do
  @moduledoc """
  How far apart two profiles are, in time and on the map, as one user is told of another: the
  other's timezone offset, and the distance rounded into a bucket in the first user's units.
  Each takes `Flirtual.Profiles.Profile`s with `timezone` loaded.
  """
  import Flirtual.Utilities, only: [timezone_offset: 1]

  @miles_countries ~w(us gb lr mm)
  @miles_buckets [50, 100, 250, 500, 1000]
  @km_buckets [100, 250, 500, 1000, 1500, 2000]

  @miles_max 4000
  @km_max 6500

  @doc "How many seconds `profile`'s timezone is ahead of `from`'s, or nil without both."
  def time_difference(%{timezone: from}, %{timezone: to})
      when is_binary(from) and is_binary(to),
      do: timezone_offset(to) - timezone_offset(from)

  def time_difference(_from, _profile), do: nil

  @doc """
  How far `profile` is from `from`, as `from` reads it ("~250mi", "<100km"); nil without both
  locations, or when it's too far to be worth saying.
  """
  def distance(
        %{longitude: lon1, latitude: lat1, country: country},
        %{longitude: lon2, latitude: lat2}
      )
      when is_number(lon1) and is_number(lat1) and is_number(lon2) and is_number(lat2) do
    {lon1, lat1}
    |> Distance.GreatCircle.distance({lon2, lat2})
    |> format(country)
  end

  def distance(_from, _profile), do: nil

  defp format(meters, country) when country in @miles_countries do
    miles = meters / 1609.34

    if miles <= @miles_max do
      case round_to_nearest(miles, @miles_buckets) do
        :max -> "#{List.last(@miles_buckets)}mi+"
        50 -> "<50mi"
        bucket -> "~#{bucket}mi"
      end
    end
  end

  defp format(meters, _country) do
    km = meters / 1000

    if km <= @km_max do
      case round_to_nearest(km, @km_buckets) do
        :max -> "#{List.last(@km_buckets)}km+"
        100 -> "<100km"
        bucket -> "~#{bucket}km"
      end
    end
  end

  defp round_to_nearest(value, [last]), do: if(value >= last, do: :max, else: last)

  defp round_to_nearest(value, [a, b | rest]),
    do: if(value <= (a + b) / 2, do: a, else: round_to_nearest(value, [b | rest]))
end
