defmodule Flirtual.Matchmaking.Signals do
  @moduledoc """
  What other areas react to in matchmaking. Listeners that call other services run in jobs, with
  `delivery: {AshOban.Signals, queue: ...}`.
  """
  use Ash.Signals

  signals do
    signal :users_matched do
      description "Two people liked each other: `user_id` liked back, `target_id` liked first."
      argument :user_id, Flirtual.LegacyShortUUID, allow_nil?: false
      argument :target_id, Flirtual.LegacyShortUUID, allow_nil?: false
      argument :kind, Flirtual.Matchmaking.Kind, allow_nil?: false
    end

    signal :users_unmatched do
      description "A like between two matched people was taken back, or one blocked the other."
      argument :user_id, Flirtual.LegacyShortUUID, allow_nil?: false
      argument :target_id, Flirtual.LegacyShortUUID, allow_nil?: false
    end
  end
end
