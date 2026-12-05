defmodule AshRest.Domain.Persisters.DefineRouter do
  @moduledoc false
  # Compiles the domain's routes into `rest_match_route/2` clauses, by method and path, most
  # specific first: where two routes differ, the one with a fixed segment wins over the one
  # with a `:param`, so `/posts/featured` is never read as a post id, whatever order the routes
  # were declared in.
  use Spark.Dsl.Transformer

  alias AshRest.Domain.Info
  alias Spark.Dsl.Transformer

  @impl true
  def transform(dsl) do
    clauses =
      dsl
      |> Info.routes()
      |> Enum.sort(&more_specific?/2)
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

  defp more_specific?(left, right) do
    left_segments = segments(left.path)
    right_segments = segments(right.path)

    left_segments
    |> Enum.zip(right_segments)
    |> Enum.find_value(:undecided, fn
      {same, same} -> nil
      {":" <> _, ":" <> _} -> nil
      {":" <> _, _} -> :right
      {_, ":" <> _} -> :left
      _ -> nil
    end)
    |> case do
      :left -> true
      :right -> false
      :undecided -> length(left_segments) >= length(right_segments)
    end
  end

  defp segments(path), do: String.split(path, "/", trim: true)
end
