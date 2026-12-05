defmodule Flirtual.Matchmaking.Queue.Limits do
  @moduledoc "How many likes and browses someone has used today, of how many."
  use Ash.TypedStruct

  typed_struct do
    field :likes, Flirtual.Matchmaking.Queue.Allowance, allow_nil?: false
    field :browses, Flirtual.Matchmaking.Queue.Allowance, allow_nil?: false

    field :reset_at, :utc_datetime,
      description: "When they reset; null in trial, which never resets."
  end
end
