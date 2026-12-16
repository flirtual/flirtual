defmodule Flirtual.Billing.Entitlement.Validations.Active do
  @moduledoc "Refuses to revoke a promotional grant that has already ended."
  use Ash.Resource.Validation

  alias Flirtual.Billing.{Entitlement, Errors}

  @impl true
  def validate(changeset, _options, _context) do
    if Entitlement.active?(changeset.data),
      do: :ok,
      else: {:error, Errors.NotPromotional.exception([])}
  end
end
