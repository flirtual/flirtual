defmodule Flirtual.Billing.Customer do
  @moduledoc """
  A user as the stores know them: their Chargebee and RevenueCat customers. Reads the `users`
  table, which `Flirtual.Accounts.User` owns and migrates.

  Reconciling asks each store what the customer holds and writes it to their entitlements. It
  runs in a job when a webhook says something changed, when an entitlement's term ends, and once
  a day for the ones webhooks can miss.
  """
  use Ash.Resource,
    domain: Flirtual.Billing,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshOban, AshRest.Resource, AshRateLimiter]

  alias Flirtual.LegacyShortUUID
  alias Flirtual.Billing.Customer

  postgres do
    table "users"
    repo Flirtual.Repo
    migrate? false
  end

  oban do
    triggers do
      trigger :reconcile do
        action :reconcile
        queue :billing
        scheduler_cron false
        max_attempts 8
        backoff &Customer.Reconcile.backoff/1
        lock_for_update? false

        worker_opts unique: [
                      period: :infinity,
                      states: [:suspended, :available, :scheduled, :retryable],
                      keys: [:primary_key]
                    ]

        worker_module_name Flirtual.Billing.Customer.AshOban.Worker.Reconcile
        scheduler_module_name Flirtual.Billing.Customer.AshOban.Scheduler.Reconcile
      end

      # An entitlement whose term has ended since it was last reconciled: it renewed, has a
      # payment pending, or lapsed.
      trigger :reconcile_ended_terms do
        action :reconcile
        queue :billing
        scheduler_cron "*/5 * * * *"
        lock_for_update? false

        where expr(
                exists(
                  entitlements,
                  store in [:app_store, :play_store, :chargebee] and kind != :consumable and
                    entitled_until <= now() and
                    (is_nil(reconciled_at) or reconciled_at < entitled_until)
                )
              )

        worker_module_name Flirtual.Billing.Customer.AshOban.Worker.ReconcileEndedTerms
        scheduler_module_name Flirtual.Billing.Customer.AshOban.Scheduler.ReconcileEndedTerms
      end

      # What webhooks and term ends can miss: lifetime refunds, terms ending soon, pending
      # payments, and rows never reconciled. `Flirtual.ObanWorkers.Daily` spreads these over the
      # day, under Chargebee's rate limit and out of the way of webhook reconciles.
      trigger :reconcile_daily do
        action :reconcile
        queue :billing
        scheduler_cron false
        max_attempts 8
        backoff &Customer.Reconcile.backoff/1
        lock_for_update? false

        where expr(
                exists(
                  entitlements,
                  store in [:app_store, :play_store, :chargebee] and kind != :consumable and
                    (is_nil(entitled_until) or is_nil(reconciled_at) or renewal_pending or
                       entitled_until > ago(2, :day))
                )
              )

        worker_module_name Flirtual.Billing.Customer.AshOban.Worker.ReconcileDaily
        scheduler_module_name Flirtual.Billing.Customer.AshOban.Scheduler.ReconcileDaily
      end
    end
  end

  rate_limit do
    backend(Flirtual.RateLimiter)

    action :reconcile_now,
      limit: 10,
      per: :timer.minutes(15),
      key: &Flirtual.RateLimiter.per_actor/2
  end

  actions do
    read :read do
      primary? true
      pagination keyset?: true, required?: false
    end

    read :with_chargebee_customer do
      filter expr(not is_nil(chargebee_id))
      pagination keyset?: true, required?: false
    end

    read :by_chargebee_id do
      get? true
      argument :chargebee_id, :string, allow_nil?: false
      filter expr(chargebee_id == ^arg(:chargebee_id))
    end

    read :by_revenuecat_id do
      get? true
      argument :revenuecat_id, :string, allow_nil?: false
      filter expr(revenuecat_id == ^arg(:revenuecat_id))
    end

    update :reconcile do
      description "Writes what each store reports the customer holds to their entitlements."
      require_atomic? false
      change Customer.FetchStoreHoldings
      manual Customer.Reconcile
      change Customer.EmitPremiumStartedOrEnded
      emit Flirtual.Billing.Signals, :premium_started, dynamic?: true
      emit Flirtual.Billing.Signals, :premium_ended, dynamic?: true
    end

    update :sync_chargebee do
      description "Brings the Chargebee customer's email and locale up to date."
      transaction? false
      require_atomic? false
      manual Customer.SyncChargebee
    end

    update :set_chargebee_id do
      accept [:chargebee_id]
    end

    action :create_checkout, :map do
      description "Opens a Chargebee hosted checkout for the plan."
      argument :plan_id, :string, allow_nil?: false
      constraints fields: Customer.Checkout.hosted_page_fields()
      transaction? false
      run Customer.Checkout
    end

    action :create_portal_session, :map do
      description "Opens a Chargebee portal session, where the actor manages payment."
      constraints fields: Customer.Checkout.portal_session_fields()
      transaction? false
      run {Customer.Checkout, portal: true}
    end

    action :reconcile_now do
      description """
      Reconciles the actor's entitlements now, after a purchase the stores may not have told us
      about yet. Queued for later when a store doesn't answer.
      """

      transaction? false
      run Customer.ReconcileNow
    end

    action :grant_promotional_premium do
      description "Gives the user promotional Premium until it is revoked."
      argument :user_id, LegacyShortUUID, allow_nil?: false
      run {Customer.Promotional, grant: true}
    end

    action :revoke_promotional_premium do
      description "Ends the user's promotional Premium now."
      argument :user_id, LegacyShortUUID, allow_nil?: false
      run {Customer.Promotional, grant: false}
    end

    action :forget do
      description """
      Deletes a deleted user's customers in each store, cancelling their Play subscriptions
      first, which would otherwise keep charging; Apple doesn't let us cancel theirs. The
      deletion calls it before committing, so a store that fails fails the deletion.
      """

      argument :chargebee_id, :string
      argument :revenuecat_id, LegacyShortUUID
      run Customer.Forget
    end

    action :cancel_subscriptions do
      description """
      Cancels the subscriptions of a retained account its user deleted, which would otherwise
      keep charging; Apple doesn't let us cancel theirs. The customers stay until it's erased.
      The deferred deletion calls it before committing, so a store that fails fails it.
      """

      argument :chargebee_id, :string
      argument :revenuecat_id, LegacyShortUUID
      run Customer.CancelSubscriptions
    end
  end

  policies do
    bypass AshOban.Checks.AshObanInteraction do
      authorize_if always()
    end

    policy action([:with_chargebee_customer, :sync_chargebee]) do
      authorize_if signal_in(Flirtual.Accounts.Signals, :user_changed)
    end

    policy action([:create_checkout, :create_portal_session, :reconcile_now]) do
      authorize_if actor_present()
    end

    policy action([:grant_promotional_premium, :revoke_promotional_premium]) do
      authorize_if {Flirtual.Checks.ActorHasTag, tag: :admin}
    end

    policy action([
             :read,
             :by_chargebee_id,
             :by_revenuecat_id,
             :reconcile,
             :set_chargebee_id,
             :forget,
             :cancel_subscriptions
           ]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :id, LegacyShortUUID, primary_key?: true, allow_nil?: false
    attribute :email, :ci_string
    attribute :chargebee_id, :string
    attribute :revenuecat_id, LegacyShortUUID
    attribute :payments_banned_at, :utc_datetime
    attribute :indef_shadowbanned_at, :utc_datetime
  end

  relationships do
    has_many :entitlements, Flirtual.Billing.Entitlement do
      destination_attribute :user_id
    end

    has_one :preferences, Flirtual.Accounts.Preferences do
      destination_attribute :user_id
    end
  end

  signals_in do
    from Flirtual.Accounts.Signals do
      on :user_changed, :sync_chargebee,
        read_action: :with_chargebee_customer,
        get_by: [id: :user_id],
        delivery: {AshOban.Signals, queue: :billing, unique: false}
    end
  end

  @doc "The customer's language, for Chargebee's pages and emails."
  def locale(%Customer{preferences: %{language: %Flirtual.Data.Locale{enabled: true, id: id}}}),
    do: id

  def locale(%Customer{}), do: Flirtual.Data.Locale.default().id
end
