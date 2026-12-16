defmodule Flirtual.Matchmaking.LikesAndPasses.Undone do
  @moduledoc "Whose answer was taken back, and whether that ended a match."
  use Ash.TypedStruct

  typed_struct do
    field :user_id, :string, allow_nil?: false, description: "Who was answered."
    field :unmatched, :boolean, allow_nil?: false

    field :conversation_id, :string,
      description: "The conversation the unmatch closes; null when it ended no match."
  end
end
