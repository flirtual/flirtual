defmodule Flirtual.Matchmaking.LikesAndPasses.Response do
  @moduledoc "What came of answering someone: whether it made a match, and of which kind."
  use Ash.TypedStruct

  typed_struct do
    field :user_id, :string, allow_nil?: false, description: "Who was answered."
    field :match, :boolean, allow_nil?: false

    field :match_kind, Flirtual.Matchmaking.Kind, description: "Null without a match."
    field :conversation_id, :string, description: "The match's conversation; null without one."

    field :queue, Flirtual.Matchmaking.Queue.State,
      allow_nil?: false,
      description: "The queue after answering, as `getQueue` gives it."
  end
end
