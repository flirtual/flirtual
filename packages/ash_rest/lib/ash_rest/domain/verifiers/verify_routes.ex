defmodule AshRest.Domain.Verifiers.VerifyRoutes do
  @moduledoc """
  Checks each route: its resource uses `AshRest.Resource`, its action is a public read action,
  each path param is an argument of the action or a public attribute, and no two routes match
  the same paths.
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
    cond do
      not AshRest.Resource.Info.rest?(resource) ->
        [{route, "#{inspect(resource)} must use the `AshRest.Resource` extension"}]

      match?(%{type: :read, public?: true}, Ash.Resource.Info.action(resource, route.action)) ->
        action = Ash.Resource.Info.action(resource, route.action)

        for param <- Route.params(route),
            not param?(resource, action, param),
            do:
              {route,
               "`:#{param}` in #{route.path} is neither an argument of #{inspect(route.action)} nor a public attribute of #{inspect(resource)}"}

      true ->
        [{route, "#{inspect(route.action)} is not a public read action on #{inspect(resource)}"}]
    end
  end

  defp param?(resource, action, param) do
    Enum.any?(action.arguments, &(to_string(&1.name) == param)) or
      Enum.any?(Ash.Resource.Info.public_attributes(resource), &(to_string(&1.name) == param))
  end

  # Every route is a GET, so two routes collide when their paths match the same requests.
  defp duplicates(routes) do
    routes
    |> Enum.group_by(&normalized(&1.path))
    |> Enum.flat_map(fn
      {_, [_]} -> []
      {_, [route | _]} -> [{route, "#{route.path} is declared twice"}]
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
