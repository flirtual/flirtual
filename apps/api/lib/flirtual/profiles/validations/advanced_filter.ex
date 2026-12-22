defmodule Flirtual.Profiles.Validations.AdvancedFilter do
  @moduledoc """
  An advanced filter's value is one its category offers, and its category is open to the
  actor: without premium, only genders, languages, popular interests and headsets.
  """
  use Ash.Resource.Validation

  alias Ash.Error.Changes.InvalidAttribute
  alias Flirtual.Data.{Country, Interest, Language, Platform, Relationship}
  alias Flirtual.Billing.Entitlement
  alias Flirtual.Errors.InvalidInput
  alias Flirtual.Profiles.AdvancedFilter, as: Categories

  @values %{
    monopoly: ~w(monogamous nonmonogamous),
    personality: ~w(openminded practical reliable freespirited friendly straightforward),
    domsub: ~w(dominant submissive switch)
  }

  @impl true
  def validate(changeset, _options, context) do
    category = Ash.Changeset.get_attribute(changeset, :category)
    value = Ash.Changeset.get_attribute(changeset, :value)

    cond do
      not valid_value?(category, value) ->
        {:error, InvalidAttribute.exception(field: :value, message: "is not in its category")}

      not (premium?(context.actor) or free?(category, value)) ->
        {:error, InvalidInput.exception(field: :category, code: :premium_required)}

      true ->
        :ok
    end
  end

  defp valid_value?(:country, value), do: value in Country.ids()
  defp valid_value?(:language, value), do: value in Language.ids()
  defp valid_value?(:relationships, value), do: value in Relationship.ids()

  defp valid_value?(category, value) when is_map_key(@values, category),
    do: value in @values[category]

  defp valid_value?(category, value) do
    case Categories.entry_module(category) do
      nil -> false
      module -> not is_nil(module.get(value))
    end
  end

  defp premium?(%Flirtual.Accounts.User{entitlements: entitlements}),
    do: Entitlement.premium?(entitlements)

  defp premium?(_), do: false

  defp free?(category, _) when category in [:gender, :language], do: true
  defp free?(:interest, value), do: match?(%Interest{category: "popular"}, Interest.get(value))
  defp free?(:platform, value), do: match?(%Platform{kind: "headset"}, Platform.get(value))
  defp free?(_, _), do: false

  @impl true
  def describe(_options),
    do: [message: "value must be in its category, and the category open to the actor", vars: []]
end
