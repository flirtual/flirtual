defmodule Flirtual.Catalog.Entry.Read do
  @moduledoc "Reads a file's entries from `packages/data`, with their text in a locale, sorted."
  use Ash.Resource.ManualRead

  alias Flirtual.Data.Locale
  alias Flirtual.Order

  @impl true
  def read(query, _data_layer_query, options, _context) do
    data = options[:data]

    with {:ok, locale} <- locale(query),
         {:ok, order} <- order(query, data) do
      entries =
        data.all()
        |> Order.sort(order, locale)
        |> Enum.map(&record(query.resource, data, &1, locale))

      Ash.Query.apply_to(query, entries)
    end
  end

  defp locale(query) do
    case Ash.Query.get_argument(query, :locale) do
      nil ->
        {:ok, Locale.default().id}

      locale ->
        if Locale.get(locale),
          do: {:ok, locale},
          else:
            {:error,
             Ash.Error.Query.InvalidArgument.exception(field: :locale, message: "is not a locale")}
    end
  end

  defp order(query, data) do
    keys =
      case Ash.Query.get_argument(query, :order) do
        keys when keys in [nil, []] -> data.endpoint().order
        keys -> Enum.map(keys, &Atom.to_string/1)
      end

    case Order.parse(data, keys) do
      {:ok, order} ->
        {:ok, order}

      :error ->
        {:error,
         Ash.Error.Query.InvalidArgument.exception(field: :order, message: "is not an order")}
    end
  end

  defp record(resource, data, %{id: id}, locale) do
    entry = data.get(id, locale)
    texts = data.texts()
    fields = resource |> Ash.Resource.Info.attributes() |> Enum.map(& &1.name)

    values =
      Map.new(fields, fn field ->
        value = Map.get(entry, field)

        {field,
         cond do
           is_nil(value) -> nil
           field in texts -> Flirtual.ICU.format(value, locale)
           true -> cast(resource, field, value)
         end}
      end)

    struct(resource, values)
  end

  defp cast(resource, field, value) do
    attribute = Ash.Resource.Info.attribute(resource, field)
    {:ok, value} = Ash.Type.cast_input(attribute.type, value, attribute.constraints)
    value
  end
end
