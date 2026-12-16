defmodule Flirtual.Matchmaking.Queue.State do
  @moduledoc """
  What someone sees of their queue: the person they answered last, the next two, and what's
  left of today's likes and browses.
  """
  use Ash.TypedStruct

  typed_struct do
    field :previous, :string, description: "Who was answered last, while undo can reach them."
    field :next, {:array, :string}, allow_nil?: false, description: "The next two people."

    field :fallback, :boolean,
      allow_nil?: false,
      description: "Whether the next person was found only after the filters were relaxed."

    field :notice, :atom,
      constraints: [one_of: [:fallback]],
      description:
        "A notice to show once: `fallback` when the queue first runs out of people who fit every filter."

    field :limits, Flirtual.Matchmaking.Queue.Limits, description: "Null without limits."
    field :can_undo, :boolean, allow_nil?: false

    field :pending, :boolean,
      allow_nil?: false,
      description: "Whether the queue is empty while it's refilled; ask again shortly."
  end
end
