defmodule AshRest.OpenApi do
  @moduledoc """
  The OpenAPI 3.1 document for an `AshRest.Router`, built from `Ash.Info.Manifest` so field
  and input types are Ash's own.

  It states the serializer's contract: a field is `required` and may be `null` when it may
  have no value; a field behind a field policy, which it then describes, is optional, sent
  only to those its policy allows; a relationship is optional and sent only when included. So
  a generated client never promises a value the viewer can't see. A custom type documents itself by exporting `json_schema/1`, which takes
  its constraints, as for AshJsonApi. A map argument that `manage_relationship` passes on is
  described as the inputs of the action it reaches.
  """

  alias Ash.Changeset.ManagedRelationshipHelpers
  alias Ash.Info.Manifest
  alias AshRest.{Audience, Includes, Route}
  alias AshRest.Resource.Info

  @doc "The document for a router's options, with its paths under `prefix`."
  @spec spec(keyword(), String.t()) :: map()
  def spec(options, prefix) do
    routes = Enum.flat_map(options[:domains], &AshRest.Domain.Info.routes/1)

    # Only the routed actions, and the reads their writes find records with: the document
    # describes nothing else, and naming them makes Ash walk each one's inputs and result even
    # on a resource it already reached another way.
    {:ok, manifest} =
      Manifest.generate(
        otp_app: Keyword.fetch!(options, :otp_app),
        action_entrypoints: routes |> Enum.flat_map(&entrypoints/1) |> Enum.uniq()
      )

    context = %{
      resources: Manifest.resource_lookup(manifest),
      actions: Manifest.action_lookup(manifest),
      types: Manifest.type_lookup(manifest),
      answer?: false
    }

    # Records and action results, as the router sends them; everything else is a request's.
    answer = %{context | answer?: true}

    %{
      openapi: "3.1.0",
      info: %{title: options[:title], version: options[:version]},
      paths: paths(routes, prefix, context),
      components: %{
        schemas:
          routes
          |> Enum.map(& &1.resource)
          |> reachable()
          |> by_type()
          |> Map.new(fn {type, resource} -> {type, resource_schema(resource, answer)} end)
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

  # Each resource under its schema name, which no two may share.
  defp by_type(resources) do
    Enum.reduce(resources, %{}, fn resource, by_type ->
      type = Info.type(resource)

      case by_type do
        %{^type => other} ->
          raise ArgumentError,
                "#{inspect(resource)} and #{inspect(other)} are both type #{inspect(type)}; " <>
                  "give one its own with `rest do type ... end`"

        _ ->
          Map.put(by_type, type, resource)
      end
    end)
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

    includable = resource |> Info.includes() |> Keyword.keys()

    relationships =
      for {name, relationship} <- manifest.relationships,
          name in includable,
          do: {name, relationship}

    restricted = Map.new(fields, fn {name, _} -> {name, Audience.describe(resource, name)} end)

    %{
      type: :object,
      description: Ash.Resource.Info.description(resource),
      properties:
        Map.new(fields, fn {name, field} ->
          {name, field_schema(field, restricted[name], context)}
        end)
        |> Map.merge(
          Map.new(relationships, fn {name, relationship} ->
            {name, relationship_schema(relationship)}
          end)
        ),
      required: for({name, _} <- fields, is_nil(restricted[name]), do: name) |> Enum.sort(),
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
    %{anyOf: [ref(destination), %{type: :null}], description: "Only sent when included."}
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

  # A struct is answered with every field, those without a value as null; a map, or anything
  # sent in, may leave out what may be nil.
  defp type_schema(%Manifest.Type{kind: kind, fields: fields}, context)
       when kind in [:map, :struct, :keyword] and is_list(fields) do
    %{
      type: :object,
      properties:
        Map.new(fields, fn field ->
          {field.name, field.type |> type_schema(context) |> nullable(field.allow_nil?)}
        end),
      required:
        for(
          field <- fields,
          (context.answer? and kind == :struct) or not field.allow_nil?,
          do: field.name
        )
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

  defp type_schema(%Manifest.Type{module: Ash.Type.File}, _context),
    do: %{type: :string, format: :binary}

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

  defp entrypoints(%Route{resource: resource, action: name} = route) do
    action = Ash.Resource.Info.action(resource, name)

    finding =
      case Route.finding_read(route, action) do
        nil -> []
        read -> [{resource, read.name}]
      end

    [{resource, name} | finding] ++ Map.values(managed(resource, action))
  end

  # The action each argument a `manage_relationship` change passes on reaches: the one that
  # updates what it matches, or else the one that creates what it doesn't.
  defp managed(resource, action) do
    for %{change: {Ash.Resource.Change.ManageRelationship, change}} <-
          Map.get(action, :changes, []),
        relationship = Ash.Resource.Info.relationship(resource, change[:relationship]),
        options = manage_options(change[:opts] || []),
        [{:destination, name} | _] <- [
          ManagedRelationshipHelpers.on_match_destination_actions(options, relationship) ||
            ManagedRelationshipHelpers.on_no_match_destination_actions(options, relationship) ||
            []
        ],
        into: %{},
        do: {change[:argument], {relationship.destination, name}}
  end

  defp manage_options(options) do
    case options[:type] do
      nil -> options
      type -> Keyword.merge(Ash.Changeset.manage_relationship_opts(type), options)
    end
  end

  defp paths(routes, prefix, context) do
    routes
    |> Enum.group_by(&openapi_path(prefix <> &1.path))
    |> Map.new(fn {path, routes} ->
      {path,
       Map.new(routes, &{&1 |> Route.method() |> String.downcase(), operation(&1, context)})}
    end)
  end

  defp operation(%Route{resource: resource} = route, context) do
    action = Ash.Resource.Info.action(resource, route.action)
    inputs = Map.fetch!(context.actions, {resource, route.action}).inputs
    path_params = Route.params(route)
    path_fields = Enum.map(path_params, &Route.field(route, &1))
    {path_inputs, other_inputs} = Enum.split_with(inputs, &(to_string(&1.name) in path_fields))

    %{
      operationId: Route.operation_id(route),
      summary: route.description || action.description,
      tags: [Info.type(resource)],
      parameters:
        path_parameters(route, action, path_params, path_inputs, context) ++
          query_parameters(route, other_inputs, context) ++
          include_parameter(route, action, context) ++ page_parameters(route, action),
      requestBody: request_body(route, other_inputs, managed(resource, action), context),
      responses:
        Map.merge(
          responses(route, action, %{context | answer?: true}),
          error_responses(route, action)
        )
    }
    |> compact()
  end

  # A path param is an input of the action, an argument of the read a write finds its record
  # with, or else an attribute the record must match.
  defp path_parameters(
         %Route{resource: resource} = route,
         action,
         path_params,
         path_inputs,
         context
       ) do
    inputs = Map.new(path_inputs, &{to_string(&1.name), &1})
    fields = Map.fetch!(context.resources, resource).fields
    finding = finding_arguments(route, action, context)

    for param <- path_params, field = Route.field(route, param) do
      type =
        case {inputs, finding} do
          {%{^field => input}, _} -> input.type
          {_, %{^field => argument}} -> argument.type
          _ -> Map.fetch!(fields, String.to_existing_atom(field)).type
        end

      %{name: param, in: :path, required: true, schema: type_schema(type, context)}
    end
  end

  defp finding_arguments(%Route{resource: resource} = route, action, context) do
    case Route.finding_read(route, action) do
      nil ->
        %{}

      read ->
        context.actions
        |> Map.fetch!({resource, read.name})
        |> Map.fetch!(:inputs)
        |> Map.new(&{to_string(&1.name), &1})
    end
  end

  # A read's other inputs are query parameters; a write's go in its body.
  defp query_parameters(%Route{type: type}, inputs, context) when type in [:get, :index] do
    for input <- inputs,
        do:
          %{
            name: input.name,
            in: :query,
            required: input.required?,
            description: input.description,
            schema: type_schema(input.type, context)
          }
          |> compact()
  end

  defp query_parameters(_route, _inputs, _context), do: []

  defp request_body(%Route{type: type}, _inputs, _managed, _context)
       when type in [:get, :index],
       do: nil

  defp request_body(_route, [], _managed, _context), do: nil

  defp request_body(%Route{body: body}, inputs, managed, context) when not is_nil(body) do
    input = Enum.find(inputs, &(&1.name == body))

    %{
      required: true,
      content: %{
        media_type([input]) => %{
          schema: input |> input_schema(managed, context) |> describe([input.description])
        }
      }
    }
  end

  defp request_body(_route, inputs, managed, context) do
    %{
      required: Enum.any?(inputs, & &1.required?),
      content: %{media_type(inputs) => %{schema: inputs_schema(inputs, managed, context)}}
    }
  end

  defp inputs_schema(inputs, managed, context) do
    %{
      type: :object,
      properties:
        Map.new(inputs, fn input ->
          {input.name,
           input
           |> input_schema(managed, context)
           |> nullable(input.allow_nil?)
           |> describe([input.description])}
        end),
      required:
        case for(input <- inputs, input.required?, do: input.name) do
          [] -> nil
          required -> Enum.sort(required)
        end,
      additionalProperties: false
    }
    |> compact()
  end

  # A free-form map that a relationship is managed with takes the inputs of the action it
  # reaches, one map or a list of them.
  defp input_schema(%{name: name, type: type}, managed, context) do
    with {:ok, action} <- Map.fetch(managed, name),
         {:ok, wrap} <- free_form(type) do
      context.actions
      |> Map.fetch!(action)
      |> Map.fetch!(:inputs)
      |> inputs_schema(%{}, context)
      |> wrap.()
    else
      _ -> type_schema(type, context)
    end
  end

  defp free_form(%Manifest.Type{kind: :map, fields: fields}) when fields in [nil, []],
    do: {:ok, & &1}

  defp free_form(%Manifest.Type{kind: :array, item_type: item}) when not is_nil(item) do
    with {:ok, _wrap} <- free_form(item), do: {:ok, &%{type: :array, items: &1}}
  end

  defp free_form(_type), do: :error

  # Files can't be sent in JSON: a body with one goes as `multipart/form-data`.
  defp media_type(inputs),
    do:
      if(Enum.any?(inputs, &file?(&1.type)), do: "multipart/form-data", else: "application/json")

  defp file?(%Manifest.Type{module: Ash.Type.File}), do: true
  defp file?(%Manifest.Type{kind: :array, item_type: item}) when not is_nil(item), do: file?(item)
  defp file?(_type), do: false

  defp responses(%Route{type: :get} = route, %{type: :action} = action, context) do
    returns = Map.fetch!(context.actions, {route.resource, action.name}).returns

    %{
      "200" =>
        json_response("OK", returns |> type_schema(context) |> nullable(returns.allow_nil?)),
      "304" => %{description: "Not modified since the `ETag` sent in `If-None-Match`."}
    }
  end

  defp responses(%Route{type: type} = route, action, _context) when type in [:get, :index] do
    %{
      "200" => json_response("OK", response_schema(route, action)),
      "304" => %{description: "Not modified since the `ETag` sent in `If-None-Match`."}
    }
  end

  defp responses(route, %{type: :create}, context),
    do: %{"201" => json_response("Created", answer_schema(route, context))}

  defp responses(route, %{type: :update}, context),
    do: %{"200" => json_response("OK", answer_schema(route, context))}

  defp responses(_route, %{type: :destroy}, _context),
    do: %{"204" => %{description: "Destroyed."}}

  defp responses(route, %{type: :action} = action, context) do
    case Map.fetch!(context.actions, {route.resource, action.name}).returns do
      nil ->
        %{"204" => %{description: "Done."}}

      returns ->
        %{
          "200" =>
            json_response("OK", returns |> type_schema(context) |> nullable(returns.allow_nil?))
        }
    end
  end

  defp answer_schema(%Route{answer: nil, resource: resource}, _context), do: ref(resource)

  defp answer_schema(%Route{answer: fields, resource: resource}, context) when is_list(fields) do
    schema = resource_schema(resource, context)

    %{
      type: :object,
      properties: Map.take(schema.properties, fields),
      required: Enum.filter(schema[:required] || [], &(&1 in fields)),
      additionalProperties: false
    }
    |> compact()
  end

  defp answer_schema(%Route{answer: name, resource: resource}, _context) do
    case Ash.Resource.Info.relationship(resource, name) do
      %{cardinality: :many, destination: destination} ->
        %{type: :array, items: ref(destination)}

      %{destination: destination} ->
        %{anyOf: [ref(destination), %{type: :null}]}
    end
  end

  # Whether the route answers with records of its resource, which `?include=` can extend.
  defp answers_with_records?(%Route{resource: resource}, %{type: :action} = action, context) do
    case Map.fetch!(context.actions, {resource, action.name}).returns do
      %{resource_module: ^resource} -> true
      %{kind: :array, item_type: %{resource_module: ^resource}} -> true
      _ -> false
    end
  end

  defp answers_with_records?(_route, action, _context), do: action.type != :destroy

  defp json_response(description, schema) do
    %{description: description, content: %{"application/json" => %{schema: schema}}}
  end

  # A route that finds a record by its path may not find one; only a write may be forbidden,
  # since a read answers with what the actor may see.
  defp error_responses(%Route{type: type}, action) do
    [
      {"400", "The request is invalid.", true},
      {"403", "The actor may not do this.", type not in [:get, :index]},
      {"404", "There is nothing here the actor may read.",
       (type == :get and action.type == :read) or action.type in [:update, :destroy]}
    ]
    |> Enum.filter(fn {_status, _description, documented?} -> documented? end)
    |> Map.new(fn {status, description, _} -> {status, error_response(description)} end)
  end

  defp include_parameter(%Route{resource: resource} = route, action, context) do
    if answers_with_records?(route, action, context),
      do: include_parameter(resource),
      else: []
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
        fields: %{type: :array, items: %{type: :string}},
        id: %{
          type: :string,
          description: "Sent with an error the server logged instead of describing it."
        }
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

  # OpenAPI 3.1 is JSON Schema: null is a type, so a schema with a `type` gains it, and one
  # without (a `$ref`, a union) becomes a choice with null. An empty schema already allows it.
  defp nullable(schema, true) when map_size(schema) == 0, do: schema

  defp nullable(%{type: type} = schema, true) do
    schema
    |> Map.put(:type, Enum.uniq(List.wrap(type) ++ [:null]))
    |> then(fn
      %{enum: values} = schema -> %{schema | enum: values ++ [nil]}
      schema -> schema
    end)
  end

  defp nullable(schema, true), do: %{anyOf: [schema, %{type: :null}]}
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
