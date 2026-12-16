defmodule AshRest.Domain.Info do
  @moduledoc "Introspection for `AshRest.Domain`."

  alias AshRest.{BaseRoute, Route}
  alias Spark.Dsl.Extension

  @doc "Every route the domain declares, each with its resource and full path."
  @spec routes(Ash.Domain.t() | Spark.Dsl.t()) :: [Route.t()]
  def routes(domain) do
    for %BaseRoute{} = base <- Extension.get_entities(domain, [:rest, :routes]),
        %Route{} = route <- base.routes do
      route = %{route | resource: base.resource, param: base.param}
      %{route | path: join(base.route, Route.route(route))}
    end
  end

  defp join(base, route) do
    case String.trim_trailing(base, "/") <> "/" <> String.trim_leading(route, "/") do
      "/" -> "/"
      path -> String.trim_trailing(path, "/")
    end
  end
end
