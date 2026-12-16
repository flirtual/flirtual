defmodule Flirtual.Matchmaking.LikesAndPasses.Preview do
  @moduledoc """
  How many people are waiting on an answer in each mode, with the newest three's avatars:
  sharp with Premium, blurred without.
  """
  use Ash.TypedStruct

  typed_struct do
    field :love, :integer, allow_nil?: false
    field :friend, :integer, allow_nil?: false
    field :thumbnails, {:array, :string}, allow_nil?: false
  end
end
