defmodule AshRest.Resource.Info do
  @moduledoc """
  Introspection for `AshRest.Resource`. Every function answers for any resource, so embedded
  resources without the extension render with the defaults.
  """

  alias Spark.Dsl.Extension

  @doc "Whether the resource uses `AshRest.Resource`."
  def rest?(resource), do: AshRest.Resource in Spark.extensions(resource)

  @doc "The resource's schema name in the OpenAPI document."
  def type(resource) do
    Extension.get_opt(resource, [:rest], :type, nil) ||
      resource |> Module.split() |> List.last() |> Macro.underscore()
  end

  @doc "The calculations and aggregates sent whenever the resource is rendered."
  def load(resource), do: Extension.get_opt(resource, [:rest], :load, [])

  @doc "The relationships a request may include, as a tree of keyword lists."
  def includes(resource), do: resource |> Extension.get_opt([:rest], :includes, []) |> tree()

  @doc "The name a field is sent under."
  def wire_name(resource, field) do
    resource
    |> Extension.get_opt([:rest], :field_names, [])
    |> Keyword.get(field, field)
  end

  @doc "The field a wire name stands for, or the name itself when it renames nothing."
  def field_name(resource, wire_name) do
    resource
    |> Extension.get_opt([:rest], :field_names, [])
    |> Enum.find_value(wire_name, fn {field, name} ->
      if to_string(name) == wire_name, do: to_string(field)
    end)
  end

  @doc "A tree in either form, `[profile: [:images]]` or `[:preferences]`, as a keyword list."
  def tree(tree) do
    Enum.map(tree, fn
      {name, children} -> {name, tree(List.wrap(children))}
      name -> {name, []}
    end)
  end
end
