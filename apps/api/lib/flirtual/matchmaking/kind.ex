defmodule Flirtual.Matchmaking.Kind do
  @moduledoc """
  The matchmaking modes: dating (`love`) and Homie Mode (`friend`). Never shrinks: rows of a
  disabled mode still load, and `Flirtual.Matchmaking.kinds/0` decides which are offered.
  """
  use Ash.Type.Enum, values: [:love, :friend]
end
