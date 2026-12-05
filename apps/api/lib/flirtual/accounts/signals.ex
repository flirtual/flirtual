defmodule Flirtual.Accounts.Signals do
  @moduledoc """
  What other areas react to in accounts. Listeners that call other services run in jobs, with
  `delivery: {AshOban.Signals, queue: ...}`.
  """
  use Ash.Signals

  signals do
    signal :user_changed do
      description "Something another area keeps a copy of changed: profile, settings, standing."
      argument :user_id, Flirtual.AshLegacyShortUUID, allow_nil?: false
    end

    signal :user_active do
      description "The user came back after an hour or more away; only their last-active time moved."
      argument :user_id, Flirtual.AshLegacyShortUUID, allow_nil?: false
    end
  end
end
