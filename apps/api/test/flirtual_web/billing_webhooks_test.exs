defmodule FlirtualWeb.BillingWebhooksTest do
  @moduledoc """
  Chargebee and RevenueCat webhooks, sent over HTTP as each provider sends them, against
  provider APIs stubbed with `Req.Test`. Each test reads back the `entitlements` rows the
  webhook leaves, so it holds whichever code receives the webhook.
  """
  use ExUnit.Case, async: false

  import Ecto.Query
  import Phoenix.ConnTest
  import Plug.Conn

  alias Flirtual.Repo

  @endpoint FlirtualWeb.Endpoint

  @chargebee_secret "chargebee-test-secret"
  @revenuecat_secret "revenuecat-test-secret"

  @customer "cb_customer_1"
  @far_future ~U[2100-01-01 00:00:00Z]
  @far_future_unix 4_102_444_800
  @past ~U[2020-01-01 00:00:00Z]

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Repo)
    Ecto.Adapters.SQL.Sandbox.mode(Repo, {:shared, self()})

    saved = Application.get_all_env(:chargebeex)
    saved_billing = Flirtual.Test.Billing.configure!(@chargebee_secret, @revenuecat_secret)

    on_exit(fn ->
      Enum.each(Application.get_all_env(:chargebeex), fn {key, _} ->
        Application.delete_env(:chargebeex, key)
      end)

      Enum.each(saved, fn {key, value} -> Application.put_env(:chargebeex, key, value) end)
      Flirtual.Test.Billing.restore!(saved_billing)
    end)

    Application.put_env(:chargebeex, :namespace, "flirtual-test")
    Application.put_env(:chargebeex, :api_key, "chargebee-test-key")
    Application.put_env(:chargebeex, :http_client, Flirtual.Billing.Chargebee.ReqClient)

    %{user: Flirtual.Test.Billing.user!(chargebee_id: @customer)}
  end

  defp chargebee(event, secret \\ @chargebee_secret),
    do: deliver("/v1/chargebee", "Basic " <> secret, event)

  defp revenuecat(event, secret \\ @revenuecat_secret),
    do: deliver("/v1/revenuecat", "Bearer " <> secret, event)

  # Jobs run as Oban runs them: the ones due now, until none are left, and never the ones
  # scheduled for later.
  defp deliver(path, authorization, event) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      conn =
        build_conn()
        |> put_req_header("authorization", authorization)
        |> put_req_header("content-type", "application/json")
        |> post(path, Jason.encode!(event))

      drain_due_jobs()
      conn
    end)
  end

  defp drain_due_jobs do
    now = DateTime.utc_now()

    queues =
      Oban.Job
      |> where([job], job.state in ["available", "scheduled"] and job.scheduled_at <= ^now)
      |> distinct(true)
      |> select([job], job.queue)
      |> Repo.all()

    if queues != [] do
      Enum.each(queues, &Oban.drain_queue(queue: &1, with_scheduled: now))
      drain_due_jobs()
    end
  end

  defp entitlements(user) do
    from(entitlement in "entitlements",
      where: entitlement.user_id == type(^Flirtual.LegacyShortUUID.decode!(user.id), Ecto.UUID),
      order_by: [entitlement.store, entitlement.kind],
      select: %{
        store: entitlement.store,
        kind: entitlement.kind,
        plan_id: entitlement.plan_id,
        entitled_until: entitlement.entitled_until,
        renews: entitlement.renews,
        renewal_pending: entitlement.renewal_pending,
        store_id: entitlement.store_id
      }
    )
    |> Repo.all()
  end

  defp insert_entitlement!(user, fields) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Repo.insert_all("entitlements", [
      Map.merge(
        %{
          id: Ecto.UUID.bingenerate(),
          user_id: user.id |> Flirtual.LegacyShortUUID.decode!() |> Ecto.UUID.dump!(),
          created_at: now,
          updated_at: now
        },
        fields
      )
    ])
  end

  defp chargebee_api(responses) do
    test = self()

    Req.Test.stub(Flirtual.Billing, fn conn ->
      send(test, {:chargebee, conn.method, conn.request_path})

      case Map.fetch(responses, {conn.method, conn.request_path}) do
        {:ok, {status, body}} -> conn |> put_status(status) |> Req.Test.json(body)
        :error -> raise "unexpected Chargebee request: #{conn.method} #{conn.request_path}"
      end
    end)
  end

  defp revenuecat_api(subscribers) do
    test = self()

    Req.Test.stub(Flirtual.Billing, fn conn ->
      send(test, {:revenuecat, conn.method, conn.request_path})

      case conn.request_path do
        "/v1/subscribers/" <> id ->
          case Map.fetch(subscribers, URI.decode_www_form(id)) do
            {:ok, subscriber} -> Req.Test.json(conn, %{"subscriber" => subscriber})
            :error -> conn |> put_status(404) |> Req.Test.json(%{})
          end

        path ->
          raise "unexpected RevenueCat request: #{conn.method} #{path}"
      end
    end)
  end

  defp chargebee_subscription(status, item_price_id) do
    %{
      "subscription" => %{
        "id" => "sub_1",
        "customer_id" => @customer,
        "status" => status,
        "current_term_end" => @far_future_unix,
        "subscription_items" => [
          %{"item_price_id" => item_price_id, "item_type" => "plan", "quantity" => 1}
        ]
      },
      "customer" => %{"id" => @customer}
    }
  end

  defp chargebee_event(id, type, content) do
    %{
      "id" => id,
      "object" => "event",
      "api_version" => "v2",
      "occurred_at" => 1_764_000_000,
      "event_type" => type,
      "content" => content
    }
  end

  describe "Chargebee" do
    test "a renewal records the subscription Chargebee holds", %{user: user} do
      chargebee_api(%{
        {"GET", "/api/v2/subscriptions"} =>
          {200, %{"list" => [chargebee_subscription("active", "3mo")]}}
      })

      conn =
        chargebee(
          chargebee_event("ev_renewed", "subscription_renewed", %{
            "customer" => %{"id" => @customer},
            "subscription" => %{"id" => "sub_1"}
          })
        )

      assert conn.status == 200

      assert entitlements(user) == [
               %{
                 store: "chargebee",
                 kind: "subscription",
                 plan_id: "three_months",
                 entitled_until: ~N[2100-01-01 00:00:00],
                 renews: true,
                 renewal_pending: false,
                 store_id: "sub_1"
               }
             ]
    end

    # Chargebee redelivers an event it didn't see acknowledged; handling it again would
    # reconcile, or cancel a subscription, twice.
    test "an event delivered twice is handled once" do
      chargebee_api(%{
        {"GET", "/api/v2/subscriptions"} =>
          {200, %{"list" => [chargebee_subscription("active", "3mo")]}}
      })

      event =
        chargebee_event("ev_twice", "subscription_renewed", %{
          "customer" => %{"id" => @customer}
        })

      assert chargebee(event).status == 200
      assert_received {:chargebee, "GET", "/api/v2/subscriptions"}

      assert chargebee(event).status == 200
      refute_received {:chargebee, _, _}
    end

    test "a non-renewing subscription stays entitled to its term end, without renewing",
         %{user: user} do
      chargebee_api(%{
        {"GET", "/api/v2/subscriptions"} =>
          {200, %{"list" => [chargebee_subscription("non_renewing", "1mo")]}}
      })

      chargebee(
        chargebee_event("ev_changed", "subscription_changed", %{
          "customer" => %{"id" => @customer}
        })
      )

      assert [%{plan_id: "monthly", entitled_until: ~N[2100-01-01 00:00:00], renews: false}] =
               entitlements(user)
    end

    test "a cancellation ends the subscription now", %{user: user} do
      insert_entitlement!(user, %{
        store: "chargebee",
        kind: "subscription",
        plan_id: "monthly",
        entitled_until: @far_future,
        renews: true,
        renewal_pending: false,
        store_id: "sub_1"
      })

      chargebee_api(%{
        {"GET", "/api/v2/subscriptions"} =>
          {200, %{"list" => [chargebee_subscription("cancelled", "1mo")]}}
      })

      before = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

      chargebee(
        chargebee_event("ev_cancelled", "subscription_cancelled", %{
          "customer" => %{"id" => @customer}
        })
      )

      assert [
               %{
                 plan_id: "monthly",
                 renews: false,
                 renewal_pending: false,
                 store_id: "sub_1",
                 entitled_until: ended
               }
             ] = entitlements(user)

      assert NaiveDateTime.compare(ended, before) != :lt
      assert NaiveDateTime.compare(ended, NaiveDateTime.utc_now()) != :gt
    end

    test "a lifetime payment records the purchase and cancels the live subscription",
         %{user: user} do
      insert_entitlement!(user, %{
        store: "chargebee",
        kind: "subscription",
        plan_id: "monthly",
        entitled_until: @far_future,
        renews: true,
        renewal_pending: false,
        store_id: "sub_1"
      })

      chargebee_api(%{
        {"POST", "/api/v2/subscriptions/sub_1/cancel_for_items"} =>
          {200, chargebee_subscription("cancelled", "1mo")},
        {"GET", "/api/v2/subscriptions"} =>
          {200, %{"list" => [chargebee_subscription("cancelled", "1mo")]}},
        {"GET", "/api/v2/transactions/txn_lifetime"} =>
          {200,
           %{
             "transaction" => %{
               "id" => "txn_lifetime",
               "customer_id" => @customer,
               "status" => "success",
               "type" => "payment",
               "amount" => 12_999
             }
           }},
        {"GET", "/api/v2/transactions"} => {200, %{"list" => []}}
      })

      chargebee(
        chargebee_event("ev_lifetime", "payment_succeeded", %{
          "customer" => %{"id" => @customer},
          "transaction" => %{"id" => "txn_lifetime"},
          "invoice" => %{"line_items" => [%{"entity_id" => "lifetime"}]}
        })
      )

      assert_received {:chargebee, "POST", "/api/v2/subscriptions/sub_1/cancel_for_items"}

      assert [
               %{
                 kind: "one_time",
                 plan_id: "lifetime",
                 entitled_until: nil,
                 renews: nil,
                 renewal_pending: nil,
                 store_id: "txn_lifetime"
               },
               %{kind: "subscription", plan_id: "monthly", renews: false}
             ] = entitlements(user)
    end

    test "a refunded lifetime is revoked", %{user: user} do
      insert_entitlement!(user, %{
        store: "chargebee",
        kind: "one_time",
        plan_id: "lifetime",
        store_id: "txn_lifetime"
      })

      chargebee_api(%{
        {"GET", "/api/v2/subscriptions"} => {200, %{"list" => []}},
        {"GET", "/api/v2/transactions/txn_lifetime"} =>
          {200,
           %{
             "transaction" => %{
               "id" => "txn_lifetime",
               "customer_id" => @customer,
               "status" => "success",
               "type" => "payment",
               "amount" => 12_999
             }
           }},
        {"GET", "/api/v2/transactions"} =>
          {200,
           %{
             "list" => [
               %{
                 "transaction" => %{
                   "id" => "txn_refund",
                   "type" => "refund",
                   "status" => "success",
                   "amount" => 12_999,
                   "refunded_txn_id" => "txn_lifetime"
                 }
               }
             ]
           }}
      })

      chargebee(
        chargebee_event("ev_refunded", "payment_refunded", %{
          "customer" => %{"id" => @customer}
        })
      )

      assert [%{kind: "one_time", plan_id: "lifetime", entitled_until: ended}] =
               entitlements(user)

      assert ended != nil
    end

    test "a webhook with the wrong secret is refused and changes nothing", %{user: user} do
      chargebee_api(%{})

      conn =
        chargebee(
          chargebee_event("ev_forged", "subscription_renewed", %{
            "customer" => %{"id" => @customer}
          }),
          "wrong-secret"
        )

      assert conn.status == 400
      refute_received {:chargebee, _, _}
      assert entitlements(user) == []
    end
  end

  defp revenuecat_event(id, type, app_user_id) do
    %{
      "api_version" => "1.0",
      "event" => %{
        "id" => id,
        "type" => type,
        "app_user_id" => app_user_id,
        "event_timestamp_ms" => 1_764_000_000_000
      }
    }
  end

  defp store_subscription(store, expires_date, signals \\ %{}) do
    Map.merge(
      %{
        "store" => store,
        "expires_date" => expires_date,
        "grace_period_expires_date" => nil,
        "unsubscribe_detected_at" => nil,
        "billing_issues_detected_at" => nil,
        "refunded_at" => nil,
        "store_transaction_id" => "2000000123456789..3"
      },
      signals
    )
  end

  describe "RevenueCat" do
    setup do
      %{user: Flirtual.Test.Billing.user!(revenuecat: true)}
    end

    test "an App Store purchase records the subscription", %{user: user} do
      revenuecat_api(%{
        user.revenuecat_id => %{
          "entitlements" => %{
            "premium" => %{
              "expires_date" => "2100-01-01T00:00:00Z",
              "product_identifier" => "LVjvu5YE7PjUJxVrkfsnMi"
            }
          },
          "subscriptions" => %{
            "LVjvu5YE7PjUJxVrkfsnMi" => store_subscription("app_store", "2100-01-01T00:00:00Z")
          },
          "non_subscriptions" => %{}
        }
      })

      conn = revenuecat(revenuecat_event("rc_purchase", "INITIAL_PURCHASE", user.revenuecat_id))

      assert conn.status == 200

      assert entitlements(user) == [
               %{
                 store: "app_store",
                 kind: "subscription",
                 plan_id: "monthly",
                 entitled_until: ~N[2100-01-01 00:00:00],
                 renews: true,
                 renewal_pending: false,
                 store_id: "2000000123456789"
               }
             ]
    end

    test "a Play Store renewal finds its plan by product and base plan", %{user: user} do
      revenuecat_api(%{
        user.revenuecat_id => %{
          "entitlements" => %{
            "premium" => %{
              "expires_date" => "2100-01-01T00:00:00Z",
              "product_identifier" => "lvjvu5ye7pjujxvrkfsnmi"
            }
          },
          "subscriptions" => %{
            "lvjvu5ye7pjujxvrkfsnmi" =>
              store_subscription("play_store", "2100-01-01T00:00:00Z", %{
                "product_plan_identifier" => "l2ffpq9p6u35azffkrubpd",
                "store_transaction_id" => "GPA.3300-1111-2222-33333..0"
              })
          },
          "non_subscriptions" => %{}
        }
      })

      revenuecat(revenuecat_event("rc_renewal", "RENEWAL", user.revenuecat_id))

      assert entitlements(user) == [
               %{
                 store: "play_store",
                 kind: "subscription",
                 plan_id: "three_months",
                 entitled_until: ~N[2100-01-01 00:00:00],
                 renews: true,
                 renewal_pending: false,
                 store_id: "GPA.3300-1111-2222-33333"
               }
             ]
    end

    test "a billing issue keeps the user entitled through the grace period", %{user: user} do
      expired = DateTime.utc_now() |> DateTime.add(-1, :day) |> DateTime.to_iso8601()

      revenuecat_api(%{
        user.revenuecat_id => %{
          "entitlements" => %{},
          "subscriptions" => %{
            "LVjvu5YE7PjUJxVrkfsnMi" =>
              store_subscription("app_store", expired, %{
                "billing_issues_detected_at" => expired,
                "grace_period_expires_date" => "2100-01-01T00:00:00Z"
              })
          },
          "non_subscriptions" => %{}
        }
      })

      revenuecat(revenuecat_event("rc_billing", "BILLING_ISSUE", user.revenuecat_id))

      assert [
               %{
                 plan_id: "monthly",
                 entitled_until: ~N[2100-01-01 00:00:00],
                 renews: true,
                 renewal_pending: true
               }
             ] = entitlements(user)
    end

    test "an expiration ends the subscription at the store's expiry", %{user: user} do
      insert_entitlement!(user, %{
        store: "app_store",
        kind: "subscription",
        plan_id: "monthly",
        entitled_until: @far_future,
        renews: true,
        renewal_pending: false,
        store_id: "2000000123456789"
      })

      revenuecat_api(%{
        user.revenuecat_id => %{
          "entitlements" => %{},
          "subscriptions" => %{
            "LVjvu5YE7PjUJxVrkfsnMi" =>
              store_subscription("app_store", DateTime.to_iso8601(@past), %{
                "unsubscribe_detected_at" => "2019-12-15T00:00:00Z"
              })
          },
          "non_subscriptions" => %{}
        }
      })

      revenuecat(revenuecat_event("rc_expired", "EXPIRATION", user.revenuecat_id))

      assert entitlements(user) == [
               %{
                 store: "app_store",
                 kind: "subscription",
                 plan_id: "monthly",
                 entitled_until: ~N[2020-01-01 00:00:00],
                 renews: false,
                 renewal_pending: false,
                 store_id: "2000000123456789"
               }
             ]
    end

    test "a lifetime purchase records a one-time entitlement", %{user: user} do
      revenuecat_api(%{
        user.revenuecat_id => %{
          "entitlements" => %{
            "premium" => %{
              "expires_date" => nil,
              "product_identifier" => "Di7Sypboma4ryhy6MUagyS"
            }
          },
          "subscriptions" => %{},
          "non_subscriptions" => %{
            "Di7Sypboma4ryhy6MUagyS" => [
              %{"store" => "app_store", "store_transaction_id" => "3000000123456789"}
            ]
          }
        }
      })

      revenuecat(revenuecat_event("rc_lifetime", "NON_RENEWING_PURCHASE", user.revenuecat_id))

      assert entitlements(user) == [
               %{
                 store: "app_store",
                 kind: "one_time",
                 plan_id: "lifetime",
                 entitled_until: nil,
                 renews: nil,
                 renewal_pending: nil,
                 store_id: "3000000123456789"
               }
             ]
    end

    test "an event for a customer we don't know is acknowledged and changes nothing",
         %{user: user} do
      revenuecat_api(%{})

      conn =
        revenuecat(revenuecat_event("rc_unknown", "RENEWAL", Flirtual.LegacyShortUUID.generate()))

      assert conn.status in 200..299
      refute_received {:revenuecat, _, _}
      assert entitlements(user) == []
    end

    test "a webhook with the wrong secret is refused and changes nothing", %{user: user} do
      revenuecat_api(%{})

      conn =
        revenuecat(
          revenuecat_event("rc_forged", "INITIAL_PURCHASE", user.revenuecat_id),
          "wrong-secret"
        )

      assert conn.status == 400
      refute_received {:revenuecat, _, _}
      assert entitlements(user) == []
    end
  end
end
