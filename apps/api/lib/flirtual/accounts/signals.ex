defmodule Flirtual.Accounts.Signals do
  @moduledoc """
  What other areas react to in accounts. Listeners that call other services run in jobs, with
  `delivery: {AshOban.Signals, queue: ...}`.
  """
  use Ash.Signals

  signals do
    signal :user_changed do
      argument :user_id, Flirtual.AshLegacyShortUUID, allow_nil?: false
    end
  end
end
