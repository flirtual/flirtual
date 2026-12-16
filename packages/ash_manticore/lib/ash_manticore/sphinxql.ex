defmodule AshManticore.SphinxQL do
  @moduledoc """
  Renders Ecto queries as SphinxQL, Manticore's dialect of SQL.

  Manticore speaks the MySQL protocol, but only its text protocol: statements carry their values
  inline. So rendering is in two steps. The query is rendered once into a
  `AshManticore.SphinxQL.Statement`, whose parts are SQL text and references to the query's
  parameters, and `interpolate/3` writes the values in, escaped, when it runs.

  Where SphinxQL differs from MySQL:

    * Columns are never qualified with a table alias.
    * `ORDER BY` takes only a column or the alias of a selected expression, and `WHERE` only
      compares a column with values. Anything else is computed in the select list under a
      generated alias, and the statement's `width` says how many leading columns were asked
      for, so the extra ones can be dropped from the result.
    * Every `SELECT` ends in a `LIMIT`, since Manticore otherwise returns 20 rows, and an
      `OPTION` clause whose `max_matches` is at least `offset + limit`, since Manticore never
      returns more rows than that.
    * `IN` outside `WHERE` is the `IN(expr, value, ...)` function.

  See https://manual.manticoresearch.com/Searching/Sorting_and_ranking and
  https://manual.manticoresearch.com/Searching/Filters.
  """

  alias Ecto.Query.{BooleanExpr, ByExpr, LimitExpr, QueryExpr, Tagged}

  defmodule Statement do
    @moduledoc """
    A rendered statement: `parts` is SQL text interleaved with `{:param, index}` references,
    `{:in, left, index, form}` tests of `left` against a list parameter, and, for a `SELECT`,
    one `{:limit, limit, offset}` holding the query's limit and offset.
    `width` is the number of columns the query selected, or `nil` when it returns no rows.
    """
    @type part ::
            iodata
            | {:param, non_neg_integer}
            | {:in, [part], non_neg_integer, :condition | :function}
            | {:limit, term, term}
    @type t :: %__MODULE__{parts: [part], width: non_neg_integer | nil}
    defstruct parts: [], width: nil

    defimpl String.Chars do
      def to_string(%{parts: parts}) do
        parts
        |> Enum.map(fn
          {:param, index} -> ["$", Integer.to_string(index)]
          {:in, _left, index, _form} -> ["IN $", Integer.to_string(index)]
          {:limit, _, _} -> "LIMIT ... OPTION ..."
          text -> text
        end)
        |> IO.iodata_to_binary()
      end
    end
  end

  # Manticore's default for `max_matches`: https://manual.manticoresearch.com/Searching/Options
  @default_max_matches 1000

  @comparisons [:==, :!=, :<, :>, :<=, :>=]
  @operators [==: " = ", !=: " != ", <: " < ", >: " > ", <=: " <= ", >=: " >= "] ++
               [+: " + ", -: " - ", *: " * ", /: " / ", and: " AND ", or: " OR "]

  ## Statements

  @doc "Renders a `SELECT`."
  def all(%Ecto.Query{} = query) do
    check_supported!(query)

    fields = query.select.fields
    state = %{hoisted: [], query: query, selected: selected_aliases(fields)}

    select =
      fields
      |> Enum.with_index()
      |> Enum.map(fn {field, index} ->
        case column(field) do
          {:ok, name} -> quote_name(name)
          :error -> [expr(field, query), " AS ", select_alias(index)]
        end
      end)

    {where, state} = where(query.wheres, state)
    {order_by, state} = order_by(query.order_bys, state)

    hoisted =
      state.hoisted
      |> Enum.reverse()
      |> Enum.map(fn {name, expression} -> [", ", expression, " AS ", name] end)

    parts =
      [
        "SELECT ",
        Enum.intersperse(select, ", "),
        hoisted,
        " FROM ",
        source(query),
        where,
        order_by,
        " "
      ]
      |> flatten()

    %Statement{
      parts: parts ++ [{:limit, limit(query.limit), limit(query.offset)}],
      width: length(fields)
    }
  end

  @doc "Renders an `UPDATE` of every row the query matches."
  def update_all(%Ecto.Query{} = query) do
    check_supported!(query)

    sets =
      for %QueryExpr{expr: expression} <- query.updates,
          {:set, fields} <- expression,
          {field, value} <- fields do
        [quote_name(field), " = ", expr(value, query)]
      end

    %Statement{
      parts:
        flatten([
          "UPDATE ",
          source(query),
          " SET ",
          Enum.intersperse(sets, ", "),
          write_where(query)
        ])
    }
  end

  @doc "Renders a `DELETE` of every row the query matches."
  def delete_all(%Ecto.Query{} = query) do
    check_supported!(query)
    %Statement{parts: flatten(["DELETE FROM ", source(query), write_where(query)])}
  end

  @doc """
  Renders an `INSERT`, or a `REPLACE` when `on_conflict` replaces every column.

  `REPLACE` swaps in the whole document, so a conflict can only replace all columns:
  https://manual.manticoresearch.com/Data_creation_and_modification/Updating_documents/REPLACE
  """
  def insert(table, header, rows, on_conflict) do
    verb =
      case on_conflict do
        {:raise, _, []} ->
          "INSERT"

        {fields, _, _} when is_list(fields) ->
          if Enum.sort(fields) == Enum.sort(header -- [:id]) or
               Enum.sort(fields) == Enum.sort(header) do
            "REPLACE"
          else
            raise ArgumentError,
                  "Manticore replaces whole documents, so an upsert must replace every column " <>
                    "(#{inspect(header)}), not #{inspect(fields)}"
          end

        other ->
          raise ArgumentError, "Manticore can't insert with on_conflict #{inspect(other)}"
      end

    {values, _} =
      Enum.map_reduce(rows, 0, fn row, index ->
        {cells, index} =
          Enum.map_reduce(row, index, fn
            nil, _index ->
              raise ArgumentError,
                    "Manticore has no DEFAULT, so every row inserted together must set the same columns"

            _field, index ->
              {{:param, index}, index + 1}
          end)

        {["(", Enum.intersperse(cells, ", "), ")"], index}
      end)

    %Statement{
      parts:
        flatten([
          verb,
          " INTO ",
          quote_name(table),
          " (",
          Enum.intersperse(Enum.map(header, &quote_name/1), ", "),
          ") VALUES ",
          Enum.intersperse(values, ", ")
        ])
    }
  end

  ## Values

  @doc """
  Writes `params` into a rendered statement, giving SQL text for the text protocol.

  `opts` may hold `:option`, the `OPTION` settings of a `SELECT`
  (https://manual.manticoresearch.com/Searching/Options). Its `max_matches` is raised to
  `offset + limit` when that is higher, and a query without a limit is limited to it.
  """
  def interpolate(%Statement{parts: parts}, params, opts \\ []) do
    params = List.to_tuple(params)

    render(parts, params, opts)
  end

  defp render(parts, params, opts) do
    Enum.map(parts, fn
      {:param, index} ->
        encode(elem(params, index))

      {:in, left, index, form} ->
        render_in(render(left, params, opts), elem(params, index), form)

      {:limit, limit, offset} ->
        limit_clause(resolve(limit, params), resolve(offset, params), opts)

      text ->
        text
    end)
  end

  defp render_in(_left, [], :condition), do: "1 = 0"
  defp render_in(_left, [], :function), do: "0"

  defp render_in(left, values, :condition),
    do: [left, " IN (", Enum.map_intersperse(values, ", ", &encode/1), ")"]

  defp render_in(left, values, :function),
    do: ["IN(", left, ", ", Enum.map_intersperse(values, ", ", &encode/1), ")"]

  defp resolve(nil, _params), do: nil
  defp resolve({:param, index}, params), do: elem(params, index)
  defp resolve(value, _params) when is_integer(value), do: value

  defp limit_clause(limit, offset, opts) do
    options = Keyword.get(opts, :option, [])
    offset = offset || 0
    max_matches = Keyword.get(options, :max_matches, @default_max_matches)
    limit = limit || max_matches - offset
    options = Keyword.put(options, :max_matches, max(max_matches, offset + limit))

    [
      "LIMIT ",
      Integer.to_string(limit),
      " OFFSET ",
      Integer.to_string(offset),
      " OPTION ",
      Enum.map_intersperse(options, ", ", fn {name, value} ->
        [option_name(name), " = ", encode(value)]
      end)
    ]
  end

  defp option_name(name) when is_atom(name) do
    name = Atom.to_string(name)

    if name =~ ~r/^[a-z_]+$/ do
      name
    else
      raise ArgumentError, "invalid Manticore option name #{inspect(name)}"
    end
  end

  @doc """
  Encodes one value as a SphinxQL literal: a list becomes the `(1, 2, 3)` tuple Manticore
  takes for a multi-value attribute, and a boolean `1` or `0`.
  """
  def encode(value) when is_integer(value), do: Integer.to_string(value)
  def encode(value) when is_float(value), do: Float.to_string(value)
  def encode(true), do: "1"
  def encode(false), do: "0"
  def encode(%Decimal{} = value), do: Decimal.to_string(value, :normal)
  def encode(value) when is_binary(value), do: [?', escape_string(value), ?']

  def encode(values) when is_list(values),
    do: ["(", Enum.map_intersperse(values, ", ", &encode/1), ")"]

  def encode(value) do
    raise ArgumentError, "Manticore can't store #{inspect(value)}"
  end

  # Manticore reads a backslash in a string literal as an escape, as MySQL does:
  # https://manual.manticoresearch.com/Searching/Full_text_matching/Escaping
  defp escape_string(value) do
    value
    |> :binary.replace("\\", "\\\\", [:global])
    |> :binary.replace("'", "\\'", [:global])
  end

  ## Clauses

  defp check_supported!(query) do
    for {clause, empty} <- [
          joins: [],
          group_bys: [],
          havings: [],
          combinations: [],
          windows: [],
          distinct: nil,
          lock: nil,
          with_ctes: nil
        ],
        Map.fetch!(query, clause) != empty do
      raise Ecto.QueryError,
        query: query,
        message: "Manticore data layer doesn't support #{clause}"
    end

    case query.from do
      %{source: {table, _schema}} when is_binary(table) -> :ok
      _ -> raise Ecto.QueryError, query: query, message: "Manticore needs a table to read from"
    end
  end

  defp source(%{from: %{source: {table, _schema}}}), do: quote_name(table)

  defp limit(nil), do: nil
  defp limit(%LimitExpr{expr: {:^, _, [index]}}), do: {:param, index}
  defp limit(%LimitExpr{expr: value}) when is_integer(value), do: value
  defp limit(%QueryExpr{expr: {:^, _, [index]}}), do: {:param, index}
  defp limit(%QueryExpr{expr: value}) when is_integer(value), do: value

  defp selected_aliases(fields) do
    fields
    |> Enum.with_index()
    |> Map.new(fn {field, index} ->
      case column(field) do
        {:ok, name} -> {field, quote_name(name)}
        :error -> {field, select_alias(index)}
      end
    end)
  end

  defp select_alias(index), do: "__select_" <> Integer.to_string(index)

  defp hoist(state, prefix, expression) do
    name = prefix <> Integer.to_string(length(state.hoisted))
    {name, %{state | hoisted: [{name, expr(expression, state.query)} | state.hoisted]}}
  end

  defp where([], state), do: {[], state}

  defp where(wheres, state) do
    {conditions, state} =
      Enum.map_reduce(wheres, state, fn %BooleanExpr{op: op, expr: expression}, state ->
        {condition, state} = condition(expression, state)
        {{op, condition}, state}
      end)

    [{_, first} | rest] = conditions

    combined =
      Enum.reduce(rest, ["(", first, ")"], fn {op, condition}, acc ->
        [acc, if(op == :or, do: " OR (", else: " AND ("), condition, ")"]
      end)

    {[" WHERE ", combined], state}
  end

  # A condition SphinxQL's WHERE takes as written, or the alias of a hoisted expression.
  defp condition({op, _, [left, right]}, state) when op in [:and, :or] do
    {left, state} = condition(left, state)
    {right, state} = condition(right, state)
    {["(", left, if(op == :and, do: " AND ", else: " OR "), right, ")"], state}
  end

  defp condition({:not, _, [inner]}, state) do
    {inner, state} = condition(inner, state)
    {["NOT (", inner, ")"], state}
  end

  defp condition(expression, state) do
    case simple_condition(expression, state.query) do
      {:ok, condition} ->
        {condition, state}

      :error ->
        {name, state} = hoist(state, "__where_", expression)
        {[name, " != 0"], state}
    end
  end

  defp write_where(%{wheres: []}), do: []

  defp write_where(%{wheres: wheres} = query) do
    conditions =
      Enum.map(wheres, fn %BooleanExpr{op: op, expr: expression} ->
        {op, write_condition(expression, query)}
      end)

    [{_, first} | rest] = conditions

    [
      " WHERE (",
      first,
      ")"
      | Enum.map(rest, fn {op, condition} ->
          [if(op == :or, do: " OR (", else: " AND ("), condition, ")"]
        end)
    ]
  end

  # UPDATE and DELETE have no select list to hoist into.
  defp write_condition({op, _, [left, right]}, query) when op in [:and, :or] do
    [
      "(",
      write_condition(left, query),
      if(op == :and, do: " AND ", else: " OR "),
      write_condition(right, query),
      ")"
    ]
  end

  defp write_condition({:not, _, [inner]}, query),
    do: ["NOT (", write_condition(inner, query), ")"]

  defp write_condition(expression, query) do
    case simple_condition(expression, query) do
      {:ok, condition} ->
        condition

      :error ->
        raise Ecto.QueryError,
          query: query,
          message:
            "Manticore can only update or delete by comparing columns with values, not #{Macro.to_string(expression)}"
    end
  end

  defp simple_condition(true, _query), do: {:ok, "1 = 1"}
  defp simple_condition(false, _query), do: {:ok, "1 = 0"}
  defp simple_condition(%Tagged{value: value}, query), do: simple_condition(value, query)

  defp simple_condition({op, _, [left, right]}, query) when op in @comparisons do
    case {operand(left), operand(right)} do
      {{:column, _}, {:value, _}} ->
        {:ok, [expr(left, query), Keyword.fetch!(@operators, op), expr(right, query)]}

      {{:value, _}, {:column, _}} ->
        {:ok, [expr(right, query), Keyword.fetch!(@operators, flip(op)), expr(left, query)]}

      _ ->
        :error
    end
  end

  defp simple_condition({:in, _, [left, right]}, query) do
    with {:column, _} <- operand(left),
         {:ok, values} <- values(right) do
      case values do
        {:list, index} -> {:ok, [{:in, flatten(expr(left, query)), index, :condition}]}
        [] -> {:ok, "1 = 0"}
        values -> {:ok, [expr(left, query), " IN (", Enum.intersperse(values, ", "), ")"]}
      end
    else
      _ -> :error
    end
  end

  defp simple_condition(expression, query) do
    case operand(expression) do
      {:column, _} -> {:ok, [expr(expression, query), " != 0"]}
      _ -> :error
    end
  end

  defp flip(:<), do: :>
  defp flip(:>), do: :<
  defp flip(:<=), do: :>=
  defp flip(:>=), do: :<=
  defp flip(op), do: op

  defp operand(%Tagged{value: value}), do: operand(value)

  defp operand(expression) do
    case column(expression) do
      {:ok, name} ->
        {:column, name}

      :error ->
        case expression do
          {:^, _, [index]} -> {:value, {:param, index}}
          value when is_number(value) or is_binary(value) or is_boolean(value) -> {:value, value}
          _ -> :other
        end
    end
  end

  defp values({:^, _, [start, length]}),
    do: {:ok, Enum.map(start..(start + length - 1)//1, &{:param, &1})}

  # A list parameter whose length is known only when it runs.
  defp values(%Tagged{value: {:^, _, [index]}}), do: {:ok, {:list, index}}
  defp values(%Tagged{value: value}), do: values(value)

  defp values(list) when is_list(list) do
    Enum.reduce_while(list, {:ok, []}, fn item, {:ok, acc} ->
      case operand(item) do
        {:value, {:param, _} = param} -> {:cont, {:ok, [param | acc]}}
        {:value, value} -> {:cont, {:ok, [encode(value) | acc]}}
        _ -> {:halt, :error}
      end
    end)
    |> case do
      {:ok, values} -> {:ok, Enum.reverse(values)}
      :error -> :error
    end
  end

  defp values(_), do: :error

  defp order_by([], state), do: {[], state}

  defp order_by(order_bys, state) do
    {terms, state} =
      for %ByExpr{expr: exprs} <- order_bys,
          {direction, expression} <- exprs,
          reduce: {[], state} do
        {terms, state} ->
          {name, state} =
            case column(expression) do
              {:ok, name} ->
                {quote_name(name), state}

              :error ->
                case Map.fetch(state.selected, expression) do
                  {:ok, name} -> {name, state}
                  :error -> hoist(state, "__order_", expression)
                end
            end

          {[[name, " ", direction(direction, state.query)] | terms], state}
      end

    {[" ORDER BY ", terms |> Enum.reverse() |> Enum.intersperse(", ")], state}
  end

  # Manticore attributes always hold a value, so where nils sort is moot.
  defp direction(direction, _query)
       when direction in [:asc, :asc_nulls_first, :asc_nulls_last],
       do: "ASC"

  defp direction(direction, _query)
       when direction in [:desc, :desc_nulls_first, :desc_nulls_last],
       do: "DESC"

  defp direction(direction, query),
    do: raise(Ecto.QueryError, query: query, message: "unsupported sort #{inspect(direction)}")

  ## Expressions

  defp column({{:., _, [{:&, _, [0]}, field]}, _, []}) when is_atom(field) or is_binary(field),
    do: {:ok, field}

  defp column(_), do: :error

  defp expr(expression, query) do
    case column(expression) do
      {:ok, name} -> quote_name(name)
      :error -> do_expr(expression, query)
    end
  end

  defp do_expr({:^, _, [index]}, _query), do: [{:param, index}]

  defp do_expr({{:., _, [{:&, _, [index]}, _field]}, _, []}, query) when index != 0,
    do: raise(Ecto.QueryError, query: query, message: "Manticore can't join tables")

  defp do_expr({:in, _, [left, right]}, query) do
    case values(right) do
      {:ok, {:list, index}} -> [{:in, flatten(expr(left, query)), index, :function}]
      {:ok, []} -> "0"
      {:ok, values} -> ["IN(", expr(left, query), ", ", Enum.intersperse(values, ", "), ")"]
      :error -> raise Ecto.QueryError, query: query, message: "IN needs a list of values"
    end
  end

  defp do_expr({:fragment, _, parts}, query) when is_list(parts) do
    Enum.map(parts, fn
      {:raw, text} -> text
      {:expr, inner} -> expr(inner, query)
    end)
  end

  defp do_expr(%Tagged{value: value}, query), do: expr(value, query)

  defp do_expr({op, _, [left, right]}, query)
       when is_atom(op) and op in unquote(Keyword.keys(@operators)) do
    ["(", expr(left, query), Keyword.fetch!(@operators, op), expr(right, query), ")"]
  end

  defp do_expr({:not, _, [inner]}, query), do: ["NOT (", expr(inner, query), ")"]

  defp do_expr(nil, query),
    do: raise(Ecto.QueryError, query: query, message: "Manticore has no NULL values")

  defp do_expr(value, _query) when is_number(value) or is_binary(value) or is_boolean(value),
    do: encode(value)

  defp do_expr(expression, query) do
    raise Ecto.QueryError,
      query: query,
      message: "Manticore doesn't support the expression #{inspect(expression)}"
  end

  @doc false
  def quote_name(name) when is_atom(name), do: quote_name(Atom.to_string(name))

  def quote_name(name) when is_binary(name) do
    if String.contains?(name, "`") do
      raise ArgumentError, "bad name #{inspect(name)}: ` is not permitted"
    end

    [?`, name, ?`]
  end

  # Flattens iodata into binaries and parameter references, merging adjacent text.
  defp flatten(iodata) do
    iodata
    |> do_flatten([])
    |> Enum.reverse()
    |> Enum.chunk_by(&is_binary/1)
    |> Enum.flat_map(fn
      [text | _] = chunk when is_binary(text) -> [IO.iodata_to_binary(chunk)]
      references -> references
    end)
  end

  defp do_flatten(list, acc) when is_list(list), do: Enum.reduce(list, acc, &do_flatten/2)
  defp do_flatten(text, acc) when is_binary(text), do: [text | acc]
  defp do_flatten(char, acc) when is_integer(char), do: [<<char::utf8>> | acc]
  defp do_flatten({:param, _} = reference, acc), do: [reference | acc]
  defp do_flatten({:in, left, index, form}, acc), do: [{:in, left, index, form} | acc]
end
