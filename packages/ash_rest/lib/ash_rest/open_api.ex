defmodule AshRest.OpenApi do
  @moduledoc """
  The OpenAPI 3.0 document for an `AshRest.Router`, built from `Ash.Info.Manifest` so field
  types are Ash's own.

  It states the serializer's contract: a field visible to everyone is `required`, and is
  `nullable` when it may have no value; a field behind a field policy is optional and says who
  gets it; a relationship is optional and sent only when included. A custom type documents
  itself by exporting `json_schema/1`, which takes its constraints, as for AshJsonApi.
  """

  alias Ash.Info.Manifest
  alias AshRest.{Audience, Includes, Route}
  alias AshRest.Resource.Info

  @doc "The document for a router's options, with its paths under `prefix`."
  @spec spec(keyword(), String.t()) :: map()
  def spec(options, prefix) do
    {:ok, manifest} = Manifest.generate(otp_app: Keyword.fetch!(options, :otp_app))

    context = %{
      resources: Manifest.resource_lookup(manifest),
      types: Manifest.type_lookup(manifest)
    }

    routes = Enum.flat_map(options[:domains], &AshRest.Domain.Info.routes/1)

    %{
      openapi: "3.0.3",
      info: %{title: options[:title], version: options[:version]},
      paths: paths(routes, prefix),
      components: %{
        schemas:
          routes
          |> Enum.map(& &1.resource)
          |> reachable()
          |> Map.new(&{Info.type(&1), resource_schema(&1, context)})
          |> Map.put("errors", errors_schema())
      }
    }
  end

  # Each routed resource and every resource it can include, transitively.
  defp reachable(resources, seen \\ MapSet.new())
  defp reachable([], seen), do: MapSet.to_list(seen)

  defp reachable([resource | rest], seen) do
    if MapSet.member?(seen, resource) do
      reachable(rest, seen)
    else
      related = included_resources(resource, Info.includes(resource))
      reachable(related ++ rest, MapSet.put(seen, resource))
    end
  end

  defp included_resources(resource, tree) do
    Enum.flat_map(tree, fn {name, children} ->
      destination = Ash.Resource.Info.relationship(resource, name).destination
      [destination | included_resources(destination, children)]
    end)
  end

  defp resource_schema(resource, context) do
    manifest = Map.fetch!(context.resources, resource)
    loaded = MapSet.new(Info.load(resource))

    fields =
      for {name, field} <- manifest.fields,
          field.kind == :attribute or MapSet.member?(loaded, name),
          do: {name, field}

    relationships =
      for {name, relationship} <- manifest.relationships,
          Info.rest?(relationship.destination),
          do: {name, relationship}

    restricted = Map.new(fields, fn {name, _} -> {name, Audience.describe(resource, name)} end)

    %{
      type: :object,
      description: Ash.Resource.Info.description(resource),
      properties:
        Map.new(fields, fn {name, field} ->
          {Info.wire_name(resource, name), field_schema(field, restricted[name], context)}
        end)
        |> Map.merge(
          Map.new(relationships, fn {name, relationship} ->
            {Info.wire_name(resource, name), relationship_schema(relationship)}
          end)
        ),
      required:
        for({name, _} <- fields, is_nil(restricted[name]), do: Info.wire_name(resource, name)),
      additionalProperties: false
    }
    |> compact()
  end

  defp field_schema(field, audience, context) do
    field.type
    |> type_schema(context)
    |> nullable(field.allow_nil?)
    |> describe([field.description, audience && "Only sent to #{audience}."])
  end

  defp relationship_schema(%{cardinality: :many, destination: destination}) do
    %{type: :array, items: ref(destination), description: "Only sent when included."}
  end

  defp relationship_schema(%{destination: destination}) do
    %{allOf: [ref(destination)], nullable: true, description: "Only sent when included."}
  end

  defp type_schema(%Manifest.Type{kind: kind}, _context)
       when kind in [:string, :ci_string, :binary, :atom, :time, :time_usec, :duration],
       do: %{type: :string}

  defp type_schema(%Manifest.Type{kind: :integer}, _context), do: %{type: :integer}
  defp type_schema(%Manifest.Type{kind: :float}, _context), do: %{type: :number}
  defp type_schema(%Manifest.Type{kind: :boolean}, _context), do: %{type: :boolean}

  defp type_schema(%Manifest.Type{kind: :decimal}, _context),
    do: %{type: :string, format: :decimal}

  defp type_schema(%Manifest.Type{kind: :uuid}, _context), do: %{type: :string, format: :uuid}
  defp type_schema(%Manifest.Type{kind: :date}, _context), do: %{type: :string, format: :date}

  defp type_schema(%Manifest.Type{kind: kind}, _context)
       when kind in [:datetime, :utc_datetime, :utc_datetime_usec, :naive_datetime],
       do: %{type: :string, format: :"date-time"}

  defp type_schema(%Manifest.Type{kind: :enum, values: values}, _context),
    do: %{type: :string, enum: Enum.map(values, &to_string/1)}

  defp type_schema(%Manifest.Type{kind: kind, item_type: item}, context)
       when kind in [:array, :tuple],
       do: %{type: :array, items: if(item, do: type_schema(item, context), else: %{})}

  defp type_schema(%Manifest.Type{kind: kind, fields: fields}, context)
       when kind in [:map, :struct, :keyword] and is_list(fields) do
    %{
      type: :object,
      properties:
        Map.new(fields, fn field ->
          {field.name, field.type |> type_schema(context) |> nullable(field.allow_nil?)}
        end),
      required: for(field <- fields, not field.allow_nil?, do: field.name)
    }
  end

  defp type_schema(%Manifest.Type{kind: kind}, _context) when kind in [:map, :struct, :keyword],
    do: %{type: :object}

  defp type_schema(%Manifest.Type{kind: :union, members: members}, context),
    do: %{oneOf: Enum.map(members, &type_schema(&1.type, context))}

  defp type_schema(%Manifest.Type{kind: kind, resource_module: resource}, _context)
       when kind in [:resource, :embedded_resource] do
    if Info.rest?(resource), do: ref(resource), else: %{type: :object}
  end

  defp type_schema(%Manifest.Type{kind: :type_ref, module: module}, context) do
    case context.types do
      %{^module => definition} -> type_schema(definition, context)
      _ -> custom_schema(module, [])
    end
  end

  defp type_schema(%Manifest.Type{module: module, constraints: constraints}, _context),
    do: custom_schema(module, constraints || [])

  # A NewType documents itself as its subtype, with its constraints, as in AshJsonApi.
  defp custom_schema(module, constraints) do
    cond do
      is_nil(module) or not Code.ensure_loaded?(module) ->
        %{}

      function_exported?(module, :json_schema, 1) ->
        module.json_schema(constraints) |> plain()

      Ash.Type.NewType.new_type?(module) ->
        custom_schema(
          Ash.Type.NewType.subtype_of(module),
          Ash.Type.NewType.constraints(module, constraints)
        )

      true ->
        %{}
    end
  end

  defp paths(routes, prefix) do
    routes
    |> Enum.group_by(&openapi_path(prefix <> &1.path))
    |> Map.new(fn {path, [route | _]} -> {path, %{get: operation(route)}} end)
  end

  defp operation(%Route{resource: resource} = route) do
    action = Ash.Resource.Info.action(resource, route.action)
    path_params = Route.params(route)

    %{
      operationId: "#{Info.type(resource)}_#{route.type}_#{route.action}",
      summary: route.description || action.description,
      tags: [Info.type(resource)],
      parameters:
        Enum.map(path_params, &%{name: &1, in: :path, required: true, schema: %{type: :string}}) ++
          argument_parameters(action, path_params) ++
          include_parameter(resource) ++ page_parameters(route, action),
      responses: %{
        "200" => %{
          description: "OK",
          content: %{"application/json" => %{schema: response_schema(route, action)}}
        },
        "304" => %{description: "Not modified since the `ETag` sent in `If-None-Match`."},
        "400" => error_response("The request is invalid."),
        "404" => error_response("There is nothing here the actor may read.")
      }
    }
    |> compact()
  end

  defp argument_parameters(action, path_params) do
    for argument <- action.arguments,
        argument.public?,
        to_string(argument.name) not in path_params,
        do:
          %{
            name: argument.name,
            in: :query,
            required: not argument.allow_nil? and is_nil(argument.default),
            description: argument.description,
            schema: %{type: :string}
          }
          |> compact()
  end

  defp include_parameter(resource) do
    case Includes.paths(resource) do
      [] ->
        []

      paths ->
        [
          %{
            name: :include,
            in: :query,
            description:
              "Relationships to include, comma-separated, from: " <> Enum.join(paths, ", ") <> ".",
            schema: %{type: :string}
          }
        ]
    end
  end

  defp page_parameters(%Route{type: :index}, %{pagination: %{offset?: true}}) do
    for name <- [:limit, :offset],
        do: %{name: name, in: :query, schema: %{type: :integer, minimum: 0}}
  end

  defp page_parameters(_route, _action), do: []

  defp response_schema(%Route{type: :get, resource: resource}, _action), do: ref(resource)

  defp response_schema(%Route{resource: resource}, %{pagination: %{offset?: true}}) do
    %{
      type: :object,
      properties: %{results: %{type: :array, items: ref(resource)}, has_more: %{type: :boolean}},
      required: [:results, :has_more]
    }
  end

  defp response_schema(%Route{resource: resource}, _action),
    do: %{type: :array, items: ref(resource)}

  defp error_response(description) do
    %{
      description: description,
      content: %{"application/json" => %{schema: %{"$ref": "#/components/schemas/errors"}}}
    }
  end

  defp errors_schema do
    error = %{
      type: :object,
      properties: %{
        code: %{type: :string},
        message: %{type: :string},
        fields: %{type: :array, items: %{type: :string}}
      },
      required: [:code, :message, :fields]
    }

    %{
      type: :object,
      properties: %{errors: %{type: :array, items: error}},
      required: [:errors]
    }
  end

  defp ref(resource), do: %{"$ref": "#/components/schemas/#{Info.type(resource)}"}

  defp openapi_path(path) do
    path
    |> String.split("/")
    |> Enum.map_join("/", fn
      ":" <> name -> "{#{name}}"
      segment -> segment
    end)
  end

  defp nullable(schema, true), do: Map.put(schema, :nullable, true)
  defp nullable(schema, _), do: schema

  defp describe(schema, sentences) do
    case Enum.reject(sentences, &is_nil/1) do
      [] -> schema
      sentences -> Map.put(schema, :description, Enum.join(sentences, " "))
    end
  end

  # Custom types may answer with `OpenApiSpex` structs; the document is plain maps.
  defp plain(%_{} = struct), do: struct |> Map.from_struct() |> plain()

  defp plain(map) when is_map(map) do
    for {key, value} <- map,
        not is_nil(value),
        key != :extensions,
        into: %{},
        do: {key, plain(value)}
  end

  defp plain(list) when is_list(list), do: Enum.map(list, &plain/1)
  defp plain(value), do: value

  defp compact(map), do: map |> Enum.reject(fn {_, value} -> is_nil(value) end) |> Map.new()
end
