defmodule AshManticore.SqlImplementation do
  @moduledoc false
  use AshSql.Implementation

  require Ecto.Query

  alias Ash.Query.Function.{Has, If, Intersects}
  alias AshManticore.Functions.{Abs, Exp, Geodist, Rand}

  @impl true
  def table(resource), do: AshManticore.DataLayer.Info.table(resource)

  @impl true
  def schema(_resource), do: nil

  @impl true
  def repo(resource, _kind), do: AshManticore.DataLayer.Info.repo(resource)

  @impl true
  def manual_relationship_function, do: :ash_manticore_join

  @impl true
  def manual_relationship_subquery_function, do: :ash_manticore_subquery

  @impl true
  def ilike?, do: false

  @impl true
  def equals_any?, do: false

  @impl true
  def array_overlap_operator?, do: false

  @impl true
  def multicolumn_distinct?, do: false

  # SphinxQL has `IF(condition, then, else)` rather than `CASE`, and `IN(mva, value, ...)`,
  # true when any value of a multi-value attribute is listed:
  # https://manual.manticoresearch.com/Functions/Arrays_and_conditions_functions
  @impl true
  def expr(
        query,
        %If{arguments: [condition, when_true, when_false]} = function,
        bindings,
        embedded?,
        acc,
        type
      ) do
    fragment(
      query,
      function,
      [
        raw: "IF(",
        expr: condition,
        raw: ", ",
        expr: when_true,
        raw: ", ",
        expr: when_false,
        raw: ")"
      ],
      bindings,
      embedded?,
      acc,
      type
    )
  end

  def expr(query, %Has{arguments: [list, value]} = function, bindings, embedded?, acc, _type) do
    fragment(
      query,
      function,
      [raw: "IN(", expr: list, raw: ", ", expr: value, raw: ")"],
      bindings,
      embedded?,
      acc,
      :boolean
    )
  end

  def expr(
        query,
        %Intersects{arguments: [list, values]} = function,
        bindings,
        embedded?,
        acc,
        _type
      )
      when is_list(values) do
    case values do
      [] ->
        {:ok, false, acc}

      values ->
        values = values |> Enum.map(&{:expr, &1}) |> Enum.intersperse({:raw, ", "})

        fragment(
          query,
          function,
          [raw: "IN(", expr: list, raw: ", "] ++ values ++ [raw: ")"],
          bindings,
          embedded?,
          acc,
          :boolean
        )
    end
  end

  def expr(query, %Exp{arguments: [x]} = function, bindings, embedded?, acc, _type) do
    fragment(query, function, [raw: "EXP(", expr: x, raw: ")"], bindings, embedded?, acc, :float)
  end

  def expr(query, %Abs{arguments: [x]} = function, bindings, embedded?, acc, type) do
    fragment(query, function, [raw: "ABS(", expr: x, raw: ")"], bindings, embedded?, acc, type)
  end

  def expr(
        query,
        %Geodist{arguments: [latitude, longitude, to_latitude, to_longitude]} = function,
        bindings,
        embedded?,
        acc,
        _type
      ) do
    fragment(
      query,
      function,
      [
        raw: "GEODIST(",
        expr: latitude,
        raw: ", ",
        expr: longitude,
        raw: ", ",
        expr: to_latitude,
        raw: ", ",
        expr: to_longitude,
        raw: ", {in=deg, out=km})"
      ],
      bindings,
      embedded?,
      acc,
      :float
    )
  end

  def expr(query, %Rand{} = function, bindings, embedded?, acc, _type) do
    fragment(query, function, [raw: "RAND()"], bindings, embedded?, acc, :float)
  end

  def expr(_query, _expr, _bindings, _embedded?, _acc, _type), do: :error

  defp fragment(query, function, arguments, bindings, embedded?, acc, type) do
    {expr, acc} =
      AshSql.Expr.dynamic_expr(
        query,
        %Ash.Query.Function.Fragment{embedded?: function.embedded?, arguments: arguments},
        bindings,
        embedded?,
        type,
        acc
      )

    {:ok, expr, acc}
  end

  @impl true
  def parameterized_type({:parameterized, _} = type, _), do: type
  def parameterized_type({:parameterized, _, _} = type, _), do: type

  def parameterized_type({:in, type}, constraints),
    do: parameterized_type({:array, type}, constraints)

  def parameterized_type({:array, type}, constraints) do
    case parameterized_type(type, constraints[:items] || []) do
      nil -> nil
      type -> {:array, type}
    end
  end

  def parameterized_type({type, constraints}, []), do: parameterized_type(type, constraints)

  def parameterized_type(type, constraints) do
    if Ash.Type.ash_type?(type) do
      if Ash.Type.cast_in_query?(type, constraints) do
        parameterized_type(Ash.Type.ecto_type(type), constraints)
      end
    else
      if is_atom(type) and function_exported?(type, :type, 1) do
        Ecto.ParameterizedType.init(type, constraints)
      else
        type
      end
    end
  end

  @impl true
  def determine_types(mod, args, returns \\ nil) do
    returns =
      case returns do
        {:parameterized, _} -> nil
        {:array, {:parameterized, _}} -> nil
        {:array, {type, constraints}} when type != :array -> {type, [items: constraints]}
        {:array, _} -> nil
        {type, constraints} -> {type, constraints}
        other -> other
      end

    {types, new_returns} = Ash.Expr.determine_types(mod, args, returns)
    {types, new_returns || returns}
  end
end
