defmodule Flirtual.Moderation.Signals do
  @moduledoc """
  What moderation tells the rest of the app. Each signal is emitted after the action's changes,
  in its transaction; listeners that call other services run in jobs
  (`delivery: {AshOban.Signals, ...}`), so a provider outage never fails a moderation action.
  """
  use Ash.Signals

  alias Flirtual.AshLegacyShortUUID

  signals do
    signal :standing_changed do
      description "A user's ban, shadowbans or warning changed, so who can see them may have."
      argument :user_id, AshLegacyShortUUID, allow_nil?: false
      argument :event_id, AshLegacyShortUUID, allow_nil?: false
    end

    signal :report_filed do
      argument :report_id, AshLegacyShortUUID, allow_nil?: false
    end

    signal :report_reviewed do
      argument :report_id, AshLegacyShortUUID, allow_nil?: false
      argument :lifted_shadowban, :boolean, allow_nil?: false
    end

    signal :appeal_filed do
      argument :appeal_id, AshLegacyShortUUID, allow_nil?: false
    end

    signal :age_verification_passed do
      argument :age_verification_id, AshLegacyShortUUID, allow_nil?: false
      argument :user_id, AshLegacyShortUUID, allow_nil?: false
    end
  end
end
