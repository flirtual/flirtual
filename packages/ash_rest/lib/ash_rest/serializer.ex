defmodule AshRest.Serializer do
  @moduledoc """
  Turns records into plain JSON-ready maps.

  A record sends its public attributes, the calculations and aggregates its `rest` `load`
  names, and the relationships the request included. A field the actor may not see (a field
  policy fails) is sent as `null`, like one without a value, so every record of a type has the
  same keys and the OpenAPI document can mark them all required. Only a relationship that
  wasn't included is left out.
  """

  alias AshRest.Resource.Info

  @doc "Renders a record, a list of them, or nil, with the relationships in `include`."
  def render(nil, _include), do: nil
  def render(records, include) when is_list(records), do: Enum.map(records, &render(&1, include))

  def render(%resource{} = record, include) do
    resource
    |> fields(include)
    |> Enum.flat_map(fn {name, children} ->
      case Map.get(record, name) do
        %Ash.NotLoaded{} -> []
        %Ash.ForbiddenField{} -> [{Info.wire_name(resource, name), nil}]
        value when is_nil(children) -> [{Info.wire_name(resource, name), value(value)}]
        value -> [{Info.wire_name(resource, name), render(value, children)}]
      end
    end)
    |> Map.new()
  end

  # Each field with the include tree under it, or nil for one that isn't a relationship.
  defp fields(resource, include) do
    attributes = Enum.map(Ash.Resource.Info.public_attributes(resource), &{&1.name, nil})
    loaded = Enum.map(Info.load(resource), &{&1, nil})
    attributes ++ loaded ++ include
  end

  defp value(%Ash.Union{value: value}), do: value(value)
  defp value(values) when is_list(values), do: Enum.map(values, &value/1)

  defp value(%resource{} = record) do
    if Ash.Resource.Info.resource?(resource),
      do: render(record, []),
      else: record
  end

  # A typed map holds its fields' values, records among them.
  defp value(map) when is_map(map), do: Map.new(map, fn {key, value} -> {key, value(value)} end)
  defp value(value), do: value
end
