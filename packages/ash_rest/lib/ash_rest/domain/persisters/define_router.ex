defmodule AshRest.Domain.Persisters.DefineRouter do
  @moduledoc false
  # Compiles the domain's routes into `rest_match_route/2` clauses, by method and path, most
  # specific first (`AshRest.Route.more_specific?/2`).
  use Spark.Dsl.Transformer

  alias AshRest.Domain.Info
  alias Spark.Dsl.Transformer

  @impl true
  def transform(dsl) do
    clauses =
      dsl
      |> Info.routes()
      |> Enum.sort(&AshRest.Route.more_specific?/2)
      |> Enum.map(&clause/1)

    fallback =
      quote do
        @doc false
        def rest_match_route(_method, _path_info), do: :error
      end

    {:ok, Transformer.eval(dsl, [], clauses ++ [fallback])}
  end

  defp clause(route) do
    segments = segments(route.path)

    pattern =
      Enum.map(segments, fn
        ":" <> name -> Macro.var(String.to_atom(name), __MODULE__)
        segment -> segment
      end)

    params =
      for ":" <> name <- segments do
        {name, Macro.var(String.to_atom(name), __MODULE__)}
      end

    quote do
      def rest_match_route(unquote(AshRest.Route.method(route)), unquote(pattern)) do
        {:ok, unquote(Macro.escape(route)), unquote({:%{}, [], params})}
      end
    end
  end

  defp segments(path), do: String.split(path, "/", trim: true)
end
