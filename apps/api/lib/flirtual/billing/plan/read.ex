defmodule Flirtual.Billing.Plan.Read do
  @moduledoc "Reads the plans from `packages/data`, named in the requested locale."
  use Ash.Resource.ManualRead

  alias Flirtual.Billing.Plan
  alias Flirtual.Data.Locale

  @impl true
  def read(query, _data_layer_query, _options, _context) do
    locale =
      case Ash.Query.get_argument(query, :locale) do
        locale when is_binary(locale) -> if Locale.get(locale), do: locale, else: default()
        _ -> default()
      end

    plans =
      for plan <- Flirtual.Data.Plan.all(locale) do
        struct(
          Plan,
          plan
          |> Map.take([:id, :product, :purchasable, :recurring, :apple_id, :google_id])
          |> Map.merge(%{
            name: Flirtual.ICU.format(plan.name, locale),
            product: String.to_existing_atom(plan.product),
            revenuecat_id: plan.revenuecat_id,
            chargebee_id: plan.chargebee_id
          })
        )
      end

    Ash.Query.apply_to(query, plans)
  end

  defp default, do: Locale.default().id
end
