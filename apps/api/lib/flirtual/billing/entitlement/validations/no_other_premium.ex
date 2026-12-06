defmodule Flirtual.Billing.Entitlement.Validations.NoOtherPremium do
  @moduledoc "Refuses a promotional grant to a user who already has Premium some other way."
  use Ash.Resource.Validation

  require Ash.Query

  alias Flirtual.Billing.{Entitlement, Errors}

  @impl true
  def validate(changeset, _options, _context) do
    user_id = Ash.Changeset.get_attribute(changeset, :user_id)

    Entitlement
    |> Ash.Query.filter(user_id == ^user_id and store != :promotional and active)
    |> Ash.exists?(authorize?: false)
    |> if(do: {:error, Errors.ExistingSubscription.exception([])}, else: :ok)
  end
end
