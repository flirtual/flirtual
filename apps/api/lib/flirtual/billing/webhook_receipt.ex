defmodule Flirtual.Billing.WebhookReceipt do
  @moduledoc """
  Every Chargebee and RevenueCat webhook received, verified and deduplicated by the store's event
  id, with how handling it went. A redelivered event is handled again only if it failed in a way
  worth retrying.
  """
  use Ash.Resource,
    domain: Flirtual.Billing,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshHooks, AshHooks.InboundDelivery]

  alias Flirtual.Billing.Webhooks

  postgres do
    table "billing_webhook_receipts"
    repo Flirtual.Repo
  end

  webhooks do
    inbound :chargebee do
      provider Webhooks.Chargebee
      secret {:app_env, [:flirtual, Flirtual.Billing.Chargebee, :signing_secret]}
      event_id &Webhooks.Chargebee.event_id/1
    end

    inbound :revenuecat do
      provider Webhooks.RevenueCat
      secret {:app_env, [:flirtual, Flirtual.Billing.RevenueCat, :signing_secret]}
      event_id &Webhooks.RevenueCat.event_id/1
    end
  end

  actions do
    defaults [:read]
  end

  policies do
    policy always() do
      forbid_if always()
    end
  end

  attributes do
    timestamps()
  end
end
