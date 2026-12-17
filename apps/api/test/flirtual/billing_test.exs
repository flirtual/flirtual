defmodule Flirtual.BillingTest do
  @moduledoc """
  Billing's actions as the app calls them, with an actor: who may read entitlements and grant
  promotional Premium, what checkout refuses, and which user changes reach Chargebee. Chargebee
  is stubbed with `Req.Test`.
  """
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Ecto.Query

  require Ash.Query

  alias Flirtual.Billing.{Customer, Entitlement, Errors, Reconciliation}
  alias Flirtual.Matchmaking.Queue
  alias Flirtual.Profiles
  alias Flirtual.Profiles.CustomWeights
  alias Flirtual.Repo
  alias Flirtual.Test.Billing

  @far_future ~U[2100-01-01 00:00:00Z]

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)
    Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})

    # Billing's own writes are under test; the jobs they enqueue run elsewhere.
    Process.put(:oban_testing, :manual)

    saved = Application.get_all_env(:chargebeex)
    saved_billing = Billing.configure!("chargebee-test-secret", "revenuecat-test-secret")

    on_exit(fn ->
      Enum.each(Application.get_all_env(:chargebeex), fn {key, _} ->
        Application.delete_env(:chargebeex, key)
      end)

      Enum.each(saved, fn {key, value} -> Application.put_env(:chargebeex, key, value) end)
      Billing.restore!(saved_billing)
    end)

    Application.put_env(:chargebeex, :namespace, "flirtual-test")
    Application.put_env(:chargebeex, :api_key, "chargebee-test-key")
    Application.put_env(:chargebeex, :http_client, Flirtual.Billing.Chargebee.ReqClient)

    :ok
  end

  defp entitlement!(user, fields) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Repo.insert_all("entitlements", [
      Map.merge(
        %{
          id: Ecto.UUID.bingenerate(),
          user_id: user.id |> Flirtual.LegacyShortUUID.decode!() |> Ecto.UUID.dump!(),
          kind: "subscription",
          created_at: now,
          updated_at: now
        },
        fields
      )
    ])
  end

  defp entitlements(user) do
    from(entitlement in "entitlements",
      where: entitlement.user_id == type(^Flirtual.LegacyShortUUID.decode!(user.id), Ecto.UUID),
      order_by: [entitlement.store, entitlement.kind],
      select: {entitlement.store, entitlement.plan_id, entitlement.entitled_until}
    )
    |> Repo.all()
  end

  defp run(action, arguments, actor) do
    Customer
    |> Ash.ActionInput.for_action(action, arguments, actor: actor)
    |> Ash.run_action()
  end

  # Every Chargebee request, with its form body, and the response the test gave for it.
  defp chargebee_api(responses) do
    test = self()

    Req.Test.stub(Flirtual.Billing, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(test, {:chargebee, conn.method, conn.request_path, URI.decode_query(body)})

      case Map.fetch(responses, {conn.method, conn.request_path}) do
        {:ok, {status, body}} -> conn |> Plug.Conn.put_status(status) |> Req.Test.json(body)
        :error -> raise "unexpected Chargebee request: #{conn.method} #{conn.request_path}"
      end
    end)
  end

  describe "reading entitlements" do
    # A policy that lets anyone read every entitlement, or hides a user's own from them.
    test "the owner and moderators see a user's entitlements; nobody else does" do
      owner = Billing.user!([])
      entitlement!(owner, %{store: "chargebee", plan_id: "monthly", entitled_until: @far_future})

      viewers = %{
        owner: owner,
        stranger: Billing.user!([]),
        moderator: Billing.user!(tags: [:moderator])
      }

      seen =
        for {name, viewer} <- viewers, action <- [:read, :list_own], into: %{} do
          rows =
            Entitlement
            |> Ash.Query.for_read(action, %{}, actor: viewer)
            |> Ash.read!()
            |> Enum.filter(&(&1.user_id == owner.id))

          {{name, action}, length(rows)}
        end

      assert seen == %{
               {:owner, :read} => 1,
               {:owner, :list_own} => 1,
               {:stranger, :read} => 0,
               {:stranger, :list_own} => 0,
               {:moderator, :read} => 1,
               {:moderator, :list_own} => 0
             }
    end
  end

  describe "promotional Premium" do
    # A policy that lets moderators, or the user themselves, hand out Premium.
    test "only admins grant or revoke it" do
      target = Billing.user!([])

      for actor <- [target, Billing.user!(tags: [:moderator])],
          action <- [:grant_promotional_premium, :revoke_promotional_premium] do
        assert {:error, %Ash.Error.Forbidden{}} = run(action, %{user_id: target.id}, actor)
      end

      assert entitlements(target) == []
    end

    # Granting over a paid subscription, which revoking would then cut short.
    test "a grant is refused while the user pays for Premium" do
      admin = Billing.user!(tags: [:admin])
      target = Billing.user!([])
      entitlement!(target, %{store: "chargebee", plan_id: "monthly", entitled_until: @far_future})

      assert {:error, %Ash.Error.Invalid{errors: [%Errors.ExistingSubscription{}]}} =
               run(:grant_promotional_premium, %{user_id: target.id}, admin)
    end

    # Revoking that leaves the grant entitling, or ends a paid one.
    test "a grant lasts until revoked, which ends it now" do
      admin = Billing.user!(tags: [:admin])
      target = Billing.user!([])

      assert :ok = run(:grant_promotional_premium, %{user_id: target.id}, admin)
      assert [{"promotional", "promotional", nil}] = entitlements(target)

      assert :ok = run(:revoke_promotional_premium, %{user_id: target.id}, admin)
      assert [{"promotional", "promotional", %NaiveDateTime{} = ended}] = entitlements(target)
      assert NaiveDateTime.compare(ended, NaiveDateTime.utc_now()) != :gt

      assert {:error, %Ash.Error.Invalid{errors: [%Errors.NotPromotional{}]}} =
               run(:revoke_promotional_premium, %{user_id: target.id}, admin)
    end

    # A grant leaving today's spent likes counted, Premium-only settings outliving Premium, or
    # the free location weight reset with them.
    test "a grant lifts today's limits, and revoking it resets Premium-only settings" do
      admin = Billing.user!(tags: [:admin])
      target = Billing.user!([])

      Ash.Seed.seed!(Queue, %{
        profile_id: target.id,
        kind: :love,
        likes_count: 7,
        passes_count: 3,
        reset_at: ~U[2026-01-02 00:00:00Z]
      })

      target.id
      |> Profiles.get_profile!(authorize?: false)
      |> Ash.Seed.update!(%{color_1: "#ff0000", color_2: "#00ff00"})

      Ash.Seed.seed!(CustomWeights, %{
        profile_id: target.id,
        location: 3.0,
        games: 4.0,
        likes: 0.0
      })

      assert :ok = run(:grant_promotional_premium, %{user_id: target.id}, admin)

      assert [%{likes_count: 0, passes_count: 0, reset_at: nil}] =
               Queue |> Ash.Query.filter(profile_id == ^target.id) |> Ash.read!(authorize?: false)

      assert :ok = run(:revoke_promotional_premium, %{user_id: target.id}, admin)

      assert %{
               color_1: nil,
               color_2: nil,
               custom_weights: %{location: 3.0, games: 1.0, likes: 1.0}
             } =
               Profiles.get_profile!(target.id, authorize?: false, load: [:custom_weights])
    end
  end

  describe "checkout" do
    # Checking the ban after asking Chargebee, which opens a customer for a banned user.
    test "a user banned from payments is refused before Chargebee hears of them" do
      chargebee_api(%{})
      user = Billing.user!(payments_banned_at: ~U[2026-01-01 00:00:00Z])

      assert {:error, %Ash.Error.Forbidden{errors: [%Errors.PaymentsBanned{}]}} =
               run(:create_checkout, %{plan_id: "monthly"}, user)

      refute_received {:chargebee, _, _, _}
    end

    # Selling a plan that isn't for sale: promotional Premium, or an id nobody defined.
    test "a plan that isn't for sale is refused" do
      chargebee_api(%{})
      user = Billing.user!(chargebee_id: "cb_buyer")

      for plan_id <- ["promotional", "no_such_plan"] do
        assert {:error, %Ash.Error.Invalid{errors: [%Errors.PlanNotAvailable{}]}} =
                 run(:create_checkout, %{plan_id: plan_id}, user)
      end

      refute_received {:chargebee, _, _, _}
    end

    # Opening a second subscription beside a live one, which would charge twice.
    test "a live subscription changes plan in place" do
      user = Billing.user!(chargebee_id: "cb_buyer")

      entitlement!(user, %{
        store: "chargebee",
        plan_id: "monthly",
        entitled_until: @far_future,
        store_id: "sub_live"
      })

      chargebee_api(%{
        {"POST", "/api/v2/hosted_pages/checkout_existing_for_items"} =>
          {200,
           %{
             "hosted_page" => %{
               "id" => "hp_1",
               "type" => "checkout_existing",
               "url" => "https://flirtual-test.chargebee.com/pages/v3/hp_1/",
               "state" => "created",
               "embed" => true,
               "created_at" => 1_764_000_000,
               "expires_at" => 1_764_003_600,
               "object" => "hosted_page"
             }
           }}
      })

      assert {:ok, %{id: "hp_1", type: "checkout_existing"}} =
               run(:create_checkout, %{plan_id: "three_months"}, user)

      assert_received {:chargebee, "POST", "/api/v2/hosted_pages/checkout_existing_for_items",
                       body}

      assert {body["subscription[id]"], body["subscription_items[item_price_id][0]"]} ==
               {"sub_live", "3mo"}
    end
  end

  describe "user changes" do
    # Syncing every user to Chargebee, which would open customers for people who never paid.
    test "reach Chargebee only for users who are its customers" do
      chargebee_api(%{
        {"POST", "/api/v2/customers/cb_known"} =>
          {200, %{"customer" => %{"id" => "cb_known", "object" => "customer"}}}
      })

      known = Billing.user!(chargebee_id: "cb_known")
      unknown = Billing.user!([])

      Oban.Testing.with_testing_mode(:manual, fn ->
        for user <- [known, unknown] do
          :ok = Flirtual.Accounts.user_changed(user.id, authorize?: false)
        end

        assert %{success: 2, failure: 0} = Oban.drain_queue(queue: :billing)
      end)

      assert_received {:chargebee, "POST", "/api/v2/customers/cb_known", body}
      assert {body["email"], body["locale"]} == {to_string(known.email), "en"}
      refute_received {:chargebee, _, _, _}
    end

    # Bug: a user whose Chargebee customer is gone retried on every change, without end.
    test "leave a user whose Chargebee customer is gone" do
      chargebee_api(%{
        {"POST", "/api/v2/customers/cb_gone"} =>
          {404, %{"api_error_code" => "resource_not_found", "message" => "Not found"}}
      })

      user = Billing.user!(chargebee_id: "cb_gone")

      Oban.Testing.with_testing_mode(:manual, fn ->
        :ok = Flirtual.Accounts.user_changed(user.id, authorize?: false)
        assert %{success: 1, failure: 0} = Oban.drain_queue(queue: :billing)
      end)
    end
  end

  describe "reconciliation" do
    @now ~U[2026-06-01 00:00:00Z]

    # A reconcile that ends the subscription but leaves Premium-only settings in place, or lifts
    # them without ending it.
    test "ending Premium resets Premium-only settings" do
      user = Billing.user!(chargebee_id: "cb_lapsed")

      entitlement!(user, %{
        store: "chargebee",
        plan_id: "monthly",
        entitled_until: @far_future,
        store_id: "sub_lapsed"
      })

      user.id
      |> Profiles.get_profile!(authorize?: false)
      |> Ash.Seed.update!(%{color_1: "#ff0000", color_2: "#00ff00"})

      chargebee_api(%{{"GET", "/api/v2/subscriptions"} => {200, %{"list" => []}}})

      user.id
      |> Flirtual.Billing.get_customer!(authorize?: false)
      |> Ash.update!(%{}, action: :reconcile, authorize?: false)

      assert [{"chargebee", "monthly", %NaiveDateTime{} = ended}] = entitlements(user)
      assert NaiveDateTime.compare(ended, NaiveDateTime.utc_now()) != :gt

      assert %{color_1: nil, color_2: nil} = Profiles.get_profile!(user.id, authorize?: false)
    end

    # Ending a store's entitlements because the store wasn't asked, as where it isn't
    # configured.
    test "leaves a store's rows alone when the store wasn't asked" do
      play = %{
        store: :play_store,
        kind: :subscription,
        plan_id: "monthly",
        entitled_until: @far_future,
        reconciled_at: nil,
        renewal_pending: false
      }

      assert Reconciliation.plan([play], [:chargebee], [], @now) ==
               %{writes: [], premium: :unchanged}

      assert %{writes: [{:update, ^play, %{entitled_until: @now, renews: false}}]} =
               Reconciliation.plan([play], [:app_store, :play_store, :chargebee], [], @now)
    end

    # Overwriting what a later reconcile wrote with what an earlier one read.
    test "skips writing when a later reconcile already has" do
      row = %{
        store: :chargebee,
        kind: :subscription,
        plan_id: "monthly",
        entitled_until: @far_future,
        reconciled_at: DateTime.add(@now, 1, :second),
        renewal_pending: false
      }

      assert Reconciliation.plan([row], [:chargebee], [], @now) == :fresher
    end

    # Timing a reconcile from when it writes rather than when it asked, so a slow store's stale
    # answer overwrites what a reconcile that asked after it wrote meanwhile.
    test "skips writing when a reconcile that asked later wrote while the store answered" do
      user = Billing.user!(chargebee_id: "cb_slow")

      entitlement!(user, %{
        store: "chargebee",
        plan_id: "monthly",
        entitled_until: @far_future,
        store_id: "sub_slow"
      })

      Req.Test.stub(Flirtual.Billing, fn conn ->
        later = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.add(1, :second)
        Repo.update_all("entitlements", set: [reconciled_at: later])
        Process.sleep(max(DateTime.diff(later, DateTime.utc_now(), :millisecond) + 1000, 0))
        Req.Test.json(conn, %{"list" => []})
      end)

      user.id
      |> Flirtual.Billing.get_customer!(authorize?: false)
      |> Ash.update!(%{}, action: :reconcile, authorize?: false)

      assert [{"chargebee", "monthly", ~N[2100-01-01 00:00:00]}] = entitlements(user)
    end

    # Catches: a store's 429 spending one of a reconcile's attempts, so a burst can discard
    # reconciles, or retrying sooner than the store asked.
    test "a rate-limited reconcile waits as long as the store asks, without spending an attempt" do
      user = Billing.user!(chargebee_id: "cb_limited")
      entitlement!(user, %{store: "chargebee", plan_id: "monthly", entitled_until: @far_future})

      Req.Test.stub(Flirtual.Billing, fn conn ->
        conn
        |> Plug.Conn.put_resp_header("retry-after", "120")
        |> Plug.Conn.put_status(429)
        |> Req.Test.json(%{"message" => "rate limited"})
      end)

      customer = Flirtual.Billing.get_customer!(user.id, authorize?: false)

      assert {:error, %{errors: [%Errors.ProviderUnavailable{retry_after: 120}]}} =
               Ash.update(customer, %{}, action: :reconcile, authorize?: false)

      Flirtual.Billing.queue_reconcile(customer)

      assert %{snoozed: 1, failure: 0, discard: 0} =
               Oban.drain_queue(queue: :billing, with_safety: false, with_recursion: false)

      assert [%{attempt: 0, meta: %{"snoozed" => 1}, scheduled_at: scheduled_at}] =
               all_enqueued(queue: :billing)

      assert_in_delta DateTime.diff(scheduled_at, DateTime.utc_now()), 120, 5
    end

    # Catches: the daily reconcile queuing every customer at once, past Chargebee's rate limit
    # and ahead of webhook reconciles, or folding into a customer's queued webhook reconcile.
    test "the daily reconcile is spread over the day, apart from webhook reconciles" do
      [first, second] =
        for name <- ["cb_daily1", "cb_daily2"] do
          user = Billing.user!(chargebee_id: name)
          entitlement!(user, %{store: "chargebee", plan_id: "monthly", entitled_until: nil})
          user
        end

      promotional = Billing.user!([])
      entitlement!(promotional, %{store: "promotional", plan_id: "promotional"})

      first.id
      |> Flirtual.Billing.get_customer!(authorize?: false)
      |> Flirtual.Billing.queue_reconcile()

      previous = Application.get_env(:flirtual, Flirtual.ObanWorkers)
      on_exit(fn -> Application.put_env(:flirtual, Flirtual.ObanWorkers, previous) end)

      Application.put_env(:flirtual, Flirtual.ObanWorkers,
        enabled_cron_tasks: [:reconcile_entitlements]
      )

      :ok = perform_job(Flirtual.ObanWorkers.Daily, %{})

      daily =
        all_enqueued(worker: Customer.AshOban.Worker.ReconcileDaily)
        |> Enum.sort_by(& &1.scheduled_at, DateTime)

      assert Enum.map(daily, & &1.args["primary_key"]["id"]) |> Enum.sort() ==
               Enum.sort([first.id, second.id])

      assert [early, late] = Enum.map(daily, & &1.scheduled_at)
      assert DateTime.diff(late, early) >= 10 * 60 * 60

      assert [_webhook] = all_enqueued(worker: Customer.AshOban.Worker.Reconcile)
    end
  end
end
