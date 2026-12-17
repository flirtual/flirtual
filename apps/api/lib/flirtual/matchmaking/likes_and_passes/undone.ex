defmodule Flirtual.Matchmaking.LikesAndPasses.Undone do
  @moduledoc "Whose answer was taken back, and whether that ended a match."
  use Ash.TypedStruct

  typed_struct do
    field :user_id, :string, allow_nil?: false, description: "Who was answered."
    field :unmatched, :boolean, allow_nil?: false

    field :conversation_id, :string,
      description: "The conversation the unmatch closes; null when it ended no match."

    field :queue, Flirtual.Matchmaking.Queue.State,
      allow_nil?: false,
      description: "The queue after undoing, as `getQueue` gives it."
  end
end
