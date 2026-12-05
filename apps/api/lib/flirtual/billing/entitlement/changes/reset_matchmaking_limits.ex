defmodule Flirtual.Billing.Entitlement.Changes.ResetMatchmakingLimits do
  @moduledoc "Lifts today's like and pass limits for a user who has just been given Premium."
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, entitlement ->
      :ok = Flirtual.Billing.Premium.started(entitlement.user_id)
      {:ok, entitlement}
    end)
  end
end
