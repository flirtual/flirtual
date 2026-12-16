defmodule Flirtual.Accounts.User.Premium do
  @moduledoc "Whether the user holds an active Premium plan (`Flirtual.Billing.Entitlement.premium?/1`)."
  use Ash.Resource.Calculation

  @impl true
  def load(_query, _options, _context), do: [entitlements: [:kind, :plan_id, :entitled_until]]

  @impl true
  def calculate(users, _options, _context),
    do: Enum.map(users, &Flirtual.Billing.Entitlement.premium?(&1.entitlements))
end
