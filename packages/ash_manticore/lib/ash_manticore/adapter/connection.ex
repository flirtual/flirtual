defmodule AshManticore.Adapter.Connection do
  @moduledoc false
  # MyXQL's connection, speaking only the text protocol: statements arrive as
  # `AshManticore.SphinxQL.Statement`s and their values are written in before they're sent.

  @behaviour Ecto.Adapters.SQL.Connection

  alias AshManticore.SphinxQL
  alias AshManticore.SphinxQL.Statement

  @impl true
  def child_spec(opts), do: MyXQL.child_spec(opts)

  @impl true
  def query(conn, %Statement{} = statement, params, opts) do
    sql = statement |> SphinxQL.interpolate(params, opts) |> IO.iodata_to_binary()

    with {:ok, result} <- MyXQL.query(conn, sql, [], text_opts(opts)) do
      {:ok, trim(result, statement.width)}
    end
  end

  def query(conn, sql, [], opts), do: MyXQL.query(conn, sql, [], text_opts(opts))

  def query(_conn, _sql, params, _opts) do
    raise ArgumentError,
          "Manticore takes no query parameters (got #{length(params)}); write values into the SQL"
  end

  @impl true
  def query_many(conn, sql, [], opts), do: MyXQL.query_many(conn, sql, [], text_opts(opts))

  @impl true
  def prepare_execute(_conn, _name, _statement, _params, _opts), do: no_prepared_statements!()

  @impl true
  def execute(_conn, _query, _params, _opts), do: no_prepared_statements!()

  @impl true
  def stream(_conn, _statement, _params, _opts) do
    raise ArgumentError, "Manticore has no cursors to stream from"
  end

  @impl true
  def to_constraints(_error, _opts), do: []

  @impl true
  def explain_query(_conn, _query, _params, _opts) do
    raise ArgumentError, "Manticore data layer doesn't support explain"
  end

  @impl true
  def all(query, _as_prefix \\ []), do: SphinxQL.all(query)

  @impl true
  def update_all(query, _prefix \\ nil), do: SphinxQL.update_all(query)

  @impl true
  def delete_all(query), do: SphinxQL.delete_all(query)

  @impl true
  def insert(prefix, table, header, rows, on_conflict, returning, placeholders, _opts),
    do: insert(prefix, table, header, rows, on_conflict, returning, placeholders)

  # The adapter's `insert/6` calls the connection without options.
  def insert(_prefix, table, header, rows, on_conflict, returning, _placeholders) do
    no_returning!(returning)
    SphinxQL.insert(table, header, rows, on_conflict)
  end

  @impl true
  def update(_prefix, _table, _fields, _filters, _returning),
    do: raise(ArgumentError, "update Manticore documents with update_all")

  @impl true
  def delete(_prefix, _table, _filters, _returning),
    do: raise(ArgumentError, "delete Manticore documents with delete_all")

  @impl true
  def execute_ddl(command), do: AshManticore.DDL.execute_ddl(command)

  @impl true
  def ddl_logs(_result), do: []

  @impl true
  def table_exists_query(table) do
    {["SHOW TABLES LIKE ", SphinxQL.encode(table)], []}
  end

  defp text_opts(opts) do
    opts
    |> Keyword.drop([:cache_statement, :option])
    |> Keyword.put(:query_type, :text)
  end

  defp trim(%MyXQL.Result{rows: rows, columns: columns} = result, width)
       when is_list(rows) and is_integer(width) do
    %{
      result
      | columns: Enum.take(columns, width),
        rows: Enum.map(rows, &Enum.take(&1, width))
    }
  end

  defp trim(result, _width), do: result

  defp no_returning!([]), do: :ok

  defp no_returning!(returning) do
    raise ArgumentError,
          "Manticore can't return #{inspect(returning)} from a write; read the row back"
  end

  defp no_prepared_statements! do
    raise ArgumentError,
          "Manticore speaks only the text protocol, which has no prepared statements"
  end
end
