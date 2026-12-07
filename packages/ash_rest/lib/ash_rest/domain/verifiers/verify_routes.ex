defmodule AshRest.Domain.Verifiers.VerifyRoutes do
  @moduledoc """
  Checks each route: its resource uses `AshRest.Resource`, its action is public and of a type
  the route can run, its `read_action` is a read on that resource, each path param is something
  the action or that read can take, its `body` is an input of the action, its `answer` names
  fields or a relationship of the resource, its `include` lies
  inside the resource's `includes` on a route that answers with records, no two routes answer
  the same method and path, and no two share an `operationId`.
  """
  use Spark.Dsl.Verifier

  alias AshRest.Resource.Info
  alias AshRest.Route
  alias Spark.Dsl.{Entity, Verifier}
  alias Spark.Error.DslError

  @impl true
  def verify(dsl_state) do
    module = Verifier.get_persisted(dsl_state, :module)
    routes = AshRest.Domain.Info.routes(dsl_state)

    routes
    |> Enum.flat_map(&problems/1)
    |> Enum.concat(duplicates(routes))
    |> Enum.concat(duplicate_operation_ids(routes))
    |> case do
      [] ->
        :ok

      [{route, message} | _] ->
        {:error,
         DslError.exception(
           module: module,
           path: [:rest, :routes, route.path],
           message: message,
           location: Entity.anno(route)
         )}
    end
  end

  defp problems(%Route{resource: resource} = route) do
    action = Ash.Resource.Info.action(resource, route.action)
    types = Route.action_types(route.type)

    cond do
      not AshRest.Resource.Info.rest?(resource) ->
        [{route, "#{inspect(resource)} must use the `AshRest.Resource` extension"}]

      is_nil(action) or not action.public? or action.type not in types ->
        [
          {route,
           "#{inspect(route.action)} is not a public #{Enum.join(types, " or ")} action on #{inspect(resource)}"}
        ]

      route.type == :get and action.type == :action and is_nil(action.returns) ->
        [{route, "#{inspect(route.action)} must return something to be behind `get`"}]

      true ->
        record_problems(route, action)
    end
  end

  # A route whose action it can run: its read_action, path params and include.
  defp record_problems(%Route{resource: resource, read_action: read_action} = route, action) do
    if read_action && not match?(%{type: :read}, Route.finding_read(route, action)) do
      [
        {route,
         "#{inspect(read_action)} is not a read action on #{inspect(resource)} that #{inspect(route.action)} finds its record with"}
      ]
    else
      for(
        param <- Route.params(route),
        field = Route.field(route, param),
        not param?(resource, route, action, field),
        do: {route, "`:#{param}` in #{route.path} is #{param_rule(route, action)}"}
      ) ++
        body_problems(route, action) ++ answer_problems(route) ++ include_problems(route, action)
    end
  end

  defp answer_problems(%Route{answer: nil}), do: []

  defp answer_problems(%Route{answer: fields, resource: resource} = route) when is_list(fields) do
    sent =
      Enum.map(Ash.Resource.Info.public_attributes(resource), & &1.name) ++ Info.load(resource)

    for field <- fields,
        field not in sent,
        do: {route, "#{field} is not a field of #{inspect(resource)} that it sends"}
  end

  defp answer_problems(%Route{answer: name, resource: resource} = route) do
    if Ash.Resource.Info.relationship(resource, name),
      do: [],
      else: [{route, "#{name} is not a relationship of #{inspect(resource)}"}]
  end

  defp body_problems(%Route{body: nil}, _action), do: []

  defp body_problems(%Route{body: body} = route, action) do
    if argument?(action, to_string(body)) or body in Map.get(action, :accept, []),
      do: [],
      else: [{route, "#{body} is not an input of #{inspect(action.name)}"}]
  end

  defp include_problems(%Route{include: []}, _action), do: []

  defp include_problems(%Route{resource: resource} = route, action) do
    cond do
      not answers_with_records?(resource, action) ->
        [{route, "#{route.path} answers with no #{inspect(resource)} to include anything in"}]

      path = outside(Info.tree(route.include), Info.includes(resource), []) ->
        [{route, "#{path} is not in the `includes` of #{inspect(resource)}"}]

      true ->
        []
    end
  end

  defp answers_with_records?(resource, %{type: :action, returns: returns}),
    do: returns in [resource, {:array, resource}]

  defp answers_with_records?(_resource, action), do: action.type != :destroy

  # The first dotted path in `tree` that `allowed` doesn't hold, or nil.
  defp outside(tree, allowed, prefix) do
    Enum.find_value(tree, fn {name, children} ->
      path = prefix ++ [name]

      case Keyword.fetch(allowed, name) do
        {:ok, allowed_children} -> outside(children, allowed_children, path)
        :error -> Enum.join(path, ".")
      end
    end)
  end

  # A route that runs on a record finds it by path params that aren't arguments: arguments of
  # the read a write finds it with, or attributes. One that doesn't passes them all to the
  # action.
  defp param?(resource, route, action, param) do
    read = Route.finding_read(route, action)

    argument?(action, param) or
      if finds_record?(route, action),
        do:
          (read != nil and argument?(read, param)) or
            Enum.any?(
              Ash.Resource.Info.public_attributes(resource),
              &(to_string(&1.name) == param)
            ),
        else: to_string(param) in Enum.map(Map.get(action, :accept, []), &to_string/1)
  end

  defp argument?(action, param), do: Enum.any?(action.arguments, &(to_string(&1.name) == param))

  defp finds_record?(_route, action), do: action.type in [:read, :update, :destroy]

  defp param_rule(route, action) do
    if finds_record?(route, action),
      do:
        "neither an argument of #{inspect(action.name)} or of the read it finds its record with, nor a public attribute",
      else: "not an input of #{inspect(action.name)}"
  end

  defp duplicates(routes) do
    routes
    |> Enum.group_by(&{Route.method(&1), normalized(&1.path)})
    |> Enum.flat_map(fn
      {_, [_]} -> []
      {{method, _}, [route | _]} -> [{route, "#{method} #{route.path} is declared twice"}]
    end)
  end

  defp duplicate_operation_ids(routes) do
    routes
    |> Enum.group_by(&Route.operation_id/1)
    |> Enum.flat_map(fn
      {_, [_]} -> []
      {id, [_, route | _]} -> [{route, "operation id #{id} is used by more than one route"}]
    end)
  end

  defp normalized(path) do
    path
    |> String.split("/", trim: true)
    |> Enum.map(fn
      ":" <> _ -> ":"
      segment -> segment
    end)
  end
end
