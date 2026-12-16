defmodule AshManticore.Functions.Rand do
  @moduledoc """
  `rand()`: a random float between 0 and 1, drawn per row by Manticore's `RAND()`
  (https://manual.manticoresearch.com/Functions/Mathematical_functions).
  """

  use Ash.Query.Function, name: :rand, eager_evaluate?: false

  def args, do: [[]]

  def returns, do: [:float]
end
