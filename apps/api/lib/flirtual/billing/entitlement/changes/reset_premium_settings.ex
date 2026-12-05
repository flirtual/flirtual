defmodule Flirtual.Billing.Entitlement.Changes.ResetPremiumSettings do
  @moduledoc "Puts a user's Premium-only settings back to their defaults once Premium ends."
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, entitlement ->
      :ok = Flirtual.Billing.Premium.ended(entitlement.user_id)
      {:ok, entitlement}
    end)
  end
end
