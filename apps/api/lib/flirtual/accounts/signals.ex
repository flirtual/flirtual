defmodule Flirtual.Accounts.Signals do
  @moduledoc """
  What other areas react to in accounts. Listeners that call other services run in jobs, with
  `delivery: {AshOban.Signals, queue: ...}`.
  """
  use Ash.Signals

  signals do
    signal :user_changed do
      description "Something another area keeps a copy of changed: profile, settings, standing."
      argument :user_id, Flirtual.LegacyShortUUID, allow_nil?: false
    end

    signal :user_returned do
      description "The user came back after an hour or more away; only their last-active time moved."
      argument :user_id, Flirtual.LegacyShortUUID, allow_nil?: false
    end

    signal :user_deletion_deferred do
      description """
      A retained account was deleted, and is kept only until its retention ends; carries what
      the stores know it by, to cancel its subscriptions.
      """

      argument :user_id, Flirtual.LegacyShortUUID, allow_nil?: false
      argument :chargebee_id, :string
      argument :revenuecat_id, Flirtual.LegacyShortUUID
    end

    signal :user_deleted do
      description """
      The account is gone. Carries what other services know the user by, since the row that
      held it no longer exists when the listeners run.
      """

      argument :user_id, Flirtual.LegacyShortUUID, allow_nil?: false
      argument :email, :string
      argument :listmonk_id, :integer
      argument :chargebee_id, :string
      argument :revenuecat_id, Flirtual.LegacyShortUUID
    end
  end
end
