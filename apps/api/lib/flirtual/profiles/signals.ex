defmodule Flirtual.Profiles.Signals do
  @moduledoc """
  What other areas react to in profiles, beside `Flirtual.Accounts.Signals.user_changed`, which
  every profile change that matchmaking reads emits too.
  """
  use Ash.Signals

  signals do
    signal :filters_changed do
      description "Who the profile wants to see changed, so its queued prospects are stale."
      argument :user_id, Flirtual.AshLegacyShortUUID, allow_nil?: false
    end
  end
end
