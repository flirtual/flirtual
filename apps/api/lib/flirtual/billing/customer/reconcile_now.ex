defmodule Flirtual.Billing.Customer.ReconcileNow do
  @moduledoc """
  Reconciles the actor at once, at most ten times in fifteen minutes. A store that doesn't
  answer leaves it to the `:reconcile` job, which retries.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Billing.{Customer, Errors}

  @window :timer.minutes(15)
  @limit 10

  @impl true
  def run(_input, _options, %{actor: actor}) do
    case ExRated.check_rate("reconcile:#{actor.id}", @window, @limit) do
      {:ok, _} -> reconcile(Ash.get!(Customer, actor.id, authorize?: false))
      {:error, _} -> {:error, Errors.RateLimited.exception([])}
    end
  end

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
