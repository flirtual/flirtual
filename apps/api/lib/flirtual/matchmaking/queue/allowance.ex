defmodule Flirtual.Matchmaking.Queue.Allowance do
  @moduledoc "How many of something someone has used, of how many."
  use Ash.TypedStruct

  typed_struct do
    field :used, :integer, allow_nil?: false
    field :max, :integer, allow_nil?: false
  end
end
