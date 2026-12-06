defmodule Flirtual.Billing.Signals do
  @moduledoc """
  What other areas react to in billing. Their listeners run in the same transaction as the
  entitlement write.
  """
  use Ash.Signals

  signals do
    signal :premium_started do
      description "The user has Premium and didn't before: a purchase, or a promotional grant."
      argument :user_id, Flirtual.AshLegacyShortUUID, allow_nil?: false
    end

    signal :premium_ended do
      description "The user had Premium and no longer does: it lapsed, or a grant was revoked."
      argument :user_id, Flirtual.AshLegacyShortUUID, allow_nil?: false
    end
  end
end
