defmodule Flirtual.Accounts.Validations.ServiceAgreement do
  @moduledoc "Refuses someone who hasn't accepted the terms, as `service_agreement_required`."
  use Ash.Resource.Validation

  alias Flirtual.Errors.InvalidInput

  @impl true
  def describe(_options), do: [message: "service agreement must be accepted", vars: []]

  @impl true
  def validate(changeset, _options, _context) do
    if Ash.Changeset.get_argument(changeset, :service_agreement) == true,
      do: :ok,
      else:
        {:error,
         InvalidInput.exception(field: :service_agreement, code: :service_agreement_required)}
  end
end
