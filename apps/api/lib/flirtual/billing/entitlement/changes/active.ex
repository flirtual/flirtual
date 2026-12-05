defmodule Flirtual.Billing.Entitlement.Changes.Active do
  @moduledoc "Refuses to end an entitlement that has already ended."
  use Ash.Resource.Validation

  alias Flirtual.Billing.Errors

  @impl true
  def validate(changeset, _options, _context) do
    case changeset.data.entitled_until do
      nil -> :ok
      until -> if DateTime.after?(until, DateTime.utc_now()), do: :ok, else: not_promotional()
    end
  end

  defp not_promotional, do: {:error, Errors.NotPromotional.exception([])}
end
