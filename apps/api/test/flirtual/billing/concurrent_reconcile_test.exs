defmodule Flirtual.Billing.ConcurrentReconcileTest do
  @moduledoc "Two reconciles of one customer at once, on real connections: the sandbox has only one."
  use ExUnit.Case, async: false

  import Ecto.Query

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Repo
  alias Flirtual.Test.Billing

  setup do
    saved = Application.get_all_env(:chargebeex)
    saved_billing = Billing.configure!("chargebee-test-secret", "revenuecat-test-secret")
    Application.put_env(:chargebeex, :namespace, "flirtual-test")
    Application.put_env(:chargebeex, :api_key, "chargebee-test-key")
    Application.put_env(:chargebeex, :http_client, Flirtual.Billing.Chargebee.ReqClient)

    on_exit(fn ->
      for {key, _} <- Application.get_all_env(:chargebeex),
          do: Application.delete_env(:chargebeex, key)

      Application.put_all_env(chargebeex: saved)
      Billing.restore!(saved_billing)
    end)
  end

  # Catches: a first purchase's reconciles both finding no entitlement to lock, so both create it
  # and one fails, or both announce that Premium started.
  test "a first purchase is recorded once, and Premium starts once" do
    Sandbox.unboxed_run(Repo, fn ->
      user = Billing.user!(chargebee_id: "cb_first")
      id = user.id |> Flirtual.LegacyShortUUID.decode!() |> Ecto.UUID.dump!()

      try do
        customer = Flirtual.Billing.get_customer!(user.id, authorize?: false)
        test = self()

        # Both have the store's answer before either writes.
        Req.Test.stub(Flirtual.Billing, fn conn ->
          send(test, {:asked, self()})
          receive do: (:answer -> :ok)

          Req.Test.json(conn, %{"list" => [%{"subscription" => subscription()}]})
        end)

        reconciles =
          for _ <- 1..2 do
            Task.async(fn ->
              # What Premium starting sets off isn't under test.
              Process.put(:oban_testing, :manual)

              Sandbox.unboxed_run(Repo, fn ->
                Ash.update(customer, %{}, action: :reconcile, authorize?: false)
              end)
            end)
          end

        asked = for _ <- 1..2, do: receive(do: ({:asked, pid} -> pid))
        Enum.each(asked, &send(&1, :answer))
        results = Task.await_many(reconciles)

        assert [{:ok, one}, {:ok, other}] = results

        assert Enum.sort([one.__metadata__.premium, other.__metadata__.premium]) ==
                 [:started, :unchanged]

        assert Repo.aggregate(from(e in "entitlements", where: e.user_id == ^id), :count) == 1
      after
        Repo.delete_all(from(u in "users", where: u.id == ^id))
      end
    end)
  end

  defp subscription do
    %{
      "id" => "sub_first",
      "status" => "active",
      "current_term_end" => DateTime.to_unix(~U[2100-01-01 00:00:00Z]),
      "subscription_items" => [%{"item_type" => "plan", "item_price_id" => "3mo"}]
    }
  end
end
