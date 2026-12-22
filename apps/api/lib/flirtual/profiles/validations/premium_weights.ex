defmodule Flirtual.Profiles.Validations.PremiumWeights do
  @moduledoc "Without premium, only the location weight may change."
  use Ash.Resource.Validation

  alias Flirtual.Billing.Entitlement
  alias Flirtual.Errors.InvalidInput

  @impl true
  def validate(changeset, options, context) do
    premium? =
      match?(%Flirtual.Accounts.User{}, context.actor) and
        Entitlement.premium?(context.actor.entitlements)

    options[:fields]
    |> Enum.filter(&Ash.Changeset.changing_attribute?(changeset, &1))
    |> Enum.reject(&(premium? or unchanged_value?(changeset, &1)))
    |> case do
      [] ->
        :ok

      fields ->
        {:error, Enum.map(fields, &InvalidInput.exception(field: &1, code: :premium_required))}
    end
  end

  # A form sends every weight back; one it didn't move isn't a premium change.
  defp unchanged_value?(changeset, field),
    do:
      Ash.Changeset.get_attribute(changeset, field) == Map.get(changeset.data, field) ||
        (is_nil(Map.get(changeset.data, field)) and
           Ash.Changeset.get_attribute(changeset, field) == 1.0)

  @impl true
  def describe(_options), do: [message: "only the location weight is free", vars: []]
end
