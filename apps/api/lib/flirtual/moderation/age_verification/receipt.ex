defmodule Flirtual.Moderation.AgeVerification.Receipt do
  @moduledoc """
  The ledger of Yoti's notifications that a check changed: each is verified, recorded once
  and handled by refreshing its check (`Flirtual.Moderation.AgeVerification.YotiProvider`).
  Served at `/v1/age-verification/notification`, the URL each Yoti session was opened with.
  """
  use Ash.Resource,
    domain: Flirtual.Moderation,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshHooks, AshHooks.InboundDelivery]

  postgres do
    table "age_verification_receipts"
    repo Flirtual.Repo
  end

  webhooks do
    inbound :yoti do
      provider Flirtual.Moderation.AgeVerification.YotiProvider
      secret {:app_env, [:flirtual, Flirtual.Yoti, :notification_public_key]}
    end
  end

  actions do
    defaults [:read]
  end

  # Only AshHooks writes receipts, without authorization.
  policies do
    policy always() do
      forbid_if always()
    end
  end

  attributes do
    create_timestamp :created_at, type: :utc_datetime
    update_timestamp :updated_at, type: :utc_datetime
  end
end
