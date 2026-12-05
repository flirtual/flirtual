defmodule Flirtual.Accounts.Entitlement.Plan do
  @moduledoc "The entitlement's plan from `packages/data`, as `GET /v1/plans` sends it."
  use Ash.Resource.Calculation

  alias Flirtual.Data.Plan

  @impl true
  def load(_query, _options, _context), do: [:plan_id]

  @impl true
  def calculate(entitlements, _options, _context) do
    Enum.map(entitlements, fn entitlement ->
      case entitlement.plan_id && Plan.get(entitlement.plan_id) do
        nil -> nil
        plan -> FlirtualWeb.DataJSON.entry(plan, nil)
      end
    end)
  end
end
