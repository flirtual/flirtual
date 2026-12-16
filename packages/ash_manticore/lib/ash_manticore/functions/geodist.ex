defmodule AshManticore.Functions.Geodist do
  @moduledoc """
  `geodist(latitude, longitude, to_latitude, to_longitude)`: the distance in kilometres between
  two points given in degrees, Manticore's `GEODIST()` with `{in=deg, out=km}`
  (https://manual.manticoresearch.com/Functions/Geo_spatial_functions).
  """

  use Ash.Query.Function, name: :geodist, eager_evaluate?: false

  def args, do: [[:float, :float, :float, :float]]

  def returns, do: [:float]
end
