defmodule AshManticore.Functions.Abs do
  @moduledoc """
  `abs(x)`: the absolute value of `x`, Manticore's `ABS()`
  (https://manual.manticoresearch.com/Functions/Mathematical_functions).
  """

  use Ash.Query.Function, name: :abs

  def args, do: [[:float], [:integer]]

  def returns, do: [:float, :integer]

  def evaluate(%{arguments: [x]}) when is_number(x), do: {:known, Kernel.abs(x)}
  def evaluate(_), do: :unknown
end
