defmodule AshManticore.Functions.Exp do
  @moduledoc """
  `exp(x)`: e raised to the power of `x`, Manticore's `EXP()`
  (https://manual.manticoresearch.com/Functions/Mathematical_functions).
  """

  use Ash.Query.Function, name: :exp

  def args, do: [[:float]]

  def returns, do: [:float]

  def evaluate(%{arguments: [x]}) when is_number(x), do: {:known, :math.exp(x)}
  def evaluate(_), do: :unknown
end
