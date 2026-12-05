defmodule Flirtual.Matchmaking.Signals do
  @moduledoc """
  What other areas react to in matchmaking. Listeners that call other services run in jobs, with
  `delivery: {AshOban.Signals, queue: ...}`.
  """
  use Ash.Signals

  signals do
    signal :matched do
      description "Two people liked each other: `user_id` liked back, `target_id` liked first."
      argument :user_id, Flirtual.AshLegacyShortUUID, allow_nil?: false
      argument :target_id, Flirtual.AshLegacyShortUUID, allow_nil?: false
      argument :kind, :atom, allow_nil?: false, constraints: [one_of: [:love, :friend]]
    end

    signal :unmatched do
      description "A like between two matched people was taken back."
      argument :user_id, Flirtual.AshLegacyShortUUID, allow_nil?: false
      argument :target_id, Flirtual.AshLegacyShortUUID, allow_nil?: false
    end
  end
end
