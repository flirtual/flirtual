defmodule Flirtual.Billing.Customer.EmitPremiumStartedOrEnded do
  @moduledoc """
  Emits `premium_started` or `premium_ended` when a reconcile changed whether the customer has
  Premium.
  """
  use Ash.Resource.Change

  alias Flirtual.Billing.Signals

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn changeset, customer ->
      case Ash.Resource.get_metadata(customer, :premium) do
        :started -> emit(changeset, :premium_started, customer)
        :ended -> emit(changeset, :premium_ended, customer)
        _unchanged -> {:ok, customer}
      end
    end)
  end

  defp emit(changeset, signal, customer) do
    with :ok <- Ash.Signals.emit(changeset, Signals, signal, %{user_id: customer.id}),
         do: {:ok, customer}
  end
end
