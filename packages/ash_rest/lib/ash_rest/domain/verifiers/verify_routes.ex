defmodule AshRest.Domain.Verifiers.VerifyRoutes do
  @moduledoc """
  Checks each route: its resource uses `AshRest.Resource`, its action is public and of a type
  the route can run, each path param is something the action can take, no two routes answer
  the same method and path, and no two share an `operationId`.
  """
  use Spark.Dsl.Verifier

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
        for param <- Route.params(route),
            not param?(resource, route, action, param),
            do: {route, "`:#{param}` in #{route.path} is #{param_rule(route, action)}"}
    end
  end

  # A route that runs on a record finds it by path params that aren't arguments; one that
  # doesn't passes them all to the action as inputs.
  defp param?(resource, route, action, param) do
    argument?(action, param) or
      if finds_record?(route, action),
        do:
          Enum.any?(Ash.Resource.Info.public_attributes(resource), &(to_string(&1.name) == param)),
        else: to_string(param) in Enum.map(Map.get(action, :accept, []), &to_string/1)
  end

  defp argument?(action, param), do: Enum.any?(action.arguments, &(to_string(&1.name) == param))

  defp finds_record?(%Route{type: type}, action),
    do: type in [:get, :index, :patch, :delete] and action.type != :action

  defp param_rule(route, action) do
    if finds_record?(route, action),
      do: "neither an argument of #{inspect(action.name)} nor a public attribute",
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
