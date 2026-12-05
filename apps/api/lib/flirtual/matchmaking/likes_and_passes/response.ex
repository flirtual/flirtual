defmodule Flirtual.Matchmaking.LikesAndPasses.Response do
  @moduledoc "What came of answering someone: whether it made a match, and of which kind."
  use Ash.TypedStruct

  typed_struct do
    field :user_id, :string, allow_nil?: false, description: "Who was answered."
    field :match, :boolean, allow_nil?: false

    field :match_kind, :atom,
      constraints: [one_of: [:love, :friend]],
      description: "Null without a match."
  end
end
