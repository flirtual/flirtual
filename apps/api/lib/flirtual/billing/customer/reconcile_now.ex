defmodule Flirtual.Billing.Customer.ReconcileNow do
  @moduledoc """
  Reconciles the actor at once. A store that doesn't answer leaves it to the `:reconcile` job,
  which retries.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Billing.Customer

  @impl true
  def run(_input, _options, %{actor: actor}),
    do: reconcile(Ash.get!(Customer, actor.id, authorize?: false))

  defp reconcile(customer) do
    case Ash.update(customer, %{}, action: :reconcile, authorize?: false) do
      {:ok, _} ->
        :ok

      {:error, _} ->
        AshOban.run_trigger(customer, :reconcile)
        :ok
    end
  end
end
