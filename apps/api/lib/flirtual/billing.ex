defmodule Flirtual.Billing do
  @moduledoc """
  What users pay for: the plans, their entitlements, and the stores that sell them, Chargebee on
  the web and the App Store and Play Store through RevenueCat.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain, Ash.Policy.Authorizer]

  alias Flirtual.Billing.{Customer, Entitlement, Plan, WebhookReceipt}

  rest do
    routes do
      base_route "/catalog/plans", Plan do
        index :list, operation_id: "listPlans"
      end

      base_route "/billing/entitlements", Entitlement do
        index :list_own, operation_id: "listEntitlements"
      end

      base_route "/billing", Customer do
        post :create_checkout, route: "/checkout", operation_id: "createCheckout"

        post :create_portal_session, route: "/portal", operation_id: "createPortalSession"

        post :reconcile_now, route: "/reconcile", operation_id: "reconcileEntitlements"
      end

      base_route "/billing/promotional-premium/:user_id", Customer do
        put :grant_promotional_premium, route: "/", operation_id: "grantPromotionalPremium"

        delete :revoke_promotional_premium,
          route: "/",
          operation_id: "revokePromotionalPremium"
      end
    end
  end

  resources do
    resource Plan

    resource Entitlement do
      define :get_entitlement_by_store_id,
        action: :by_store_id,
        args: [:store_id],
        not_found_error?: false

      define :record_purchase, action: :record_purchase
    end

    resource Customer do
      define :get_customer, action: :read, get_by: [:id], not_found_error?: false

      define :get_customer_by_chargebee_id,
        action: :by_chargebee_id,
        args: [:chargebee_id],
        not_found_error?: false

      define :get_customer_by_revenuecat_id,
        action: :by_revenuecat_id,
        args: [:revenuecat_id],
        not_found_error?: false

      define :forget_customer,
        action: :forget,
        args: [:chargebee_id, :revenuecat_id],
        default_options: [authorize?: false]

      define :cancel_customer_subscriptions,
        action: :cancel_subscriptions,
        args: [:chargebee_id, :revenuecat_id],
        default_options: [authorize?: false]
    end

    resource WebhookReceipt
  end

  policies do
    policy always() do
      authorize_if Flirtual.Checks.ActorNotBanned
    end
  end

  @doc "Queues a reconcile of the customer's entitlements, retried until the stores answer."
  def queue_reconcile(%Customer{} = customer, opts \\ []) do
    AshOban.run_trigger(customer, :reconcile, opts)
    :ok
  end
end
