defmodule AshManticore.DataLayer do
  @manticore %Spark.Dsl.Section{
    name: :manticore,
    describe: "Where the resource is stored in Manticore.",
    examples: [
      """
      manticore do
        repo MyApp.SearchRepo
        table "profiles"
      end
      """
    ],
    schema: [
      repo: [
        type: {:behaviour, Ecto.Repo},
        required: true,
        doc: "An `Ecto.Repo` using `AshManticore.Adapter`."
      ],
      table: [
        type: :string,
        required: true,
        doc: "The real-time table that holds the resource."
      ]
    ]
  }

  @moduledoc """
  An Ash data layer for Manticore Search.

  Reads and writes are built by `AshSql` as Ecto queries and rendered as SphinxQL by
  `AshManticore.Adapter`, so filters, sorts and expression calculations work as they do in
  AshPostgres, within what Manticore can do:

    * The primary key is `id`, Manticore's document id: a positive integer the resource sets.
    * Every attribute holds a value; Manticore has no `NULL`.
    * `{:array, :integer}` attributes are `multi64` multi-value attributes. Filter them with
      `has(tags, 1)` and `intersects(tags, [1, 2])`.
    * `if/2` is SphinxQL's `IF()`, and `exp/1` and `rand/0` are `EXP()` and `RAND()`, so a
      score can be a calculation that a read sorts on.
    * Create inserts and upsert replaces, both through `bulk_create`. An upsert replaces the
      whole document, so it can't keep the stored value of any attribute.
    * Update and destroy work one record at a time, by id, and aren't atomic.
    * A read without a limit returns up to `max_matches` rows, 1000 unless the query sets it
      (https://manual.manticoresearch.com/Searching/Options). Set `OPTION` settings with
      `Ash.Query.set_context(query, %{data_layer: %{option: [max_matches: 5000]}})`.

  There are no relationships, aggregates or transactions. Create a resource's table with
  `create_table/1`.
  """

  @behaviour Ash.DataLayer

  use Spark.Dsl.Extension, sections: [@manticore]

  import Ecto.Query, only: [from: 2]

  alias AshManticore.DataLayer.Info
  alias AshManticore.SqlImplementation

  @filter_exprs [
    Ash.Query.BooleanExpression,
    Ash.Query.Not,
    Ash.Query.Operator.Eq,
    Ash.Query.Operator.NotEq,
    Ash.Query.Operator.GreaterThan,
    Ash.Query.Operator.GreaterThanOrEqual,
    Ash.Query.Operator.LessThan,
    Ash.Query.Operator.LessThanOrEqual,
    Ash.Query.Operator.In,
    Ash.Query.Operator.Basic.Plus,
    Ash.Query.Operator.Basic.Minus,
    Ash.Query.Operator.Basic.Times,
    Ash.Query.Operator.Basic.Div,
    Ash.Query.Function.Has,
    Ash.Query.Function.If,
    Ash.Query.Function.Intersects,
    Ash.Query.Function.Type,
    AshManticore.Functions.Abs,
    AshManticore.Functions.Exp,
    AshManticore.Functions.Geodist,
    AshManticore.Functions.Rand
  ]

  @impl true
  def can?(_, :read), do: true
  def can?(_, :create), do: true
  def can?(_, :update), do: true
  def can?(_, :destroy), do: true
  def can?(_, :upsert), do: true
  def can?(_, :bulk_create), do: true
  def can?(_, :filter), do: true
  def can?(_, :boolean_filter), do: true
  def can?(_, :nested_expressions), do: true
  def can?(_, :sort), do: true
  def can?(_, {:sort, _}), do: true
  def can?(_, :limit), do: true
  def can?(_, :offset), do: true
  def can?(_, :select), do: true
  def can?(_, :expression_calculation), do: true
  def can?(_, :expression_calculation_sort), do: true
  def can?(_, {:filter_expr, %module{}}), do: module in @filter_exprs
  # Ash asks about a function it has already evaluated to a value, as `-0.5` from `-(0.5)`.
  def can?(_, {:filter_expr, value}), do: not Ash.Expr.expr?(value)
  def can?(_, _), do: false

  @impl true
  def functions(_resource),
    do: [
      AshManticore.Functions.Abs,
      AshManticore.Functions.Exp,
      AshManticore.Functions.Geodist,
      AshManticore.Functions.Rand
    ]

  @impl true
  def source(resource), do: Info.table(resource)

  @impl true
  def resource_to_query(resource, _domain) do
    from(row in {Info.table(resource), resource}, [])
  end

  @impl true
  def set_context(resource, query, context) do
    query = from(row in query, as: ^0)
    {:ok, AshSql.Bindings.default_bindings(query, resource, SqlImplementation, context)}
  end

  @impl true
  def filter(query, filter, resource) do
    AshSql.Filter.filter(query, filter, resource, [])
  end

  @impl true
  def sort(query, sort, _resource) do
    {:ok, Map.update!(query, :__ash_bindings__, &Map.put(&1, :sort, sort))}
  end

  @impl true
  def select(query, select, resource) do
    query = AshSql.Bindings.default_bindings(query, resource, SqlImplementation)
    {:ok, from(row in query, select: struct(row, ^Enum.uniq(select)))}
  end

  @impl true
  def limit(query, nil, _resource), do: {:ok, query}
  def limit(query, limit, _resource), do: {:ok, from(row in query, limit: ^limit)}

  @impl true
  def offset(query, nil, _resource), do: {:ok, query}
  def offset(query, 0, _resource), do: {:ok, query}
  def offset(query, offset, _resource), do: {:ok, from(row in query, offset: ^offset)}

  @impl true
  def add_calculations(query, calculations, resource) do
    AshSql.Calculation.add_calculations(
      query,
      calculations,
      resource,
      query.__ash_bindings__.root_binding,
      true
    )
  end

  @impl true
  def run_query(query, resource) do
    with {:ok, query} <- AshSql.Sort.apply_sort(query, query.__ash_bindings__[:sort], resource) do
      # AshSql keeps the sort as an `order` window too, for queries that wrap this one.
      query = %{query | windows: Keyword.delete(query.windows, :order)}
      option = query.__ash_bindings__.context[:data_layer][:option] || []

      {:ok,
       query
       |> Info.repo(resource).all(option: option)
       |> AshSql.Query.remap_mapped_fields(query)}
    end
  rescue
    error -> {:error, Ash.Error.to_ash_error(error, __STACKTRACE__)}
  end

  @impl true
  def create(resource, changeset) do
    with {:ok, [record]} <-
           bulk_create(resource, [changeset], %{single?: true, return_records?: true}) do
      {:ok, record}
    end
  end

  @impl true
  def upsert(resource, changeset, keys, _identity \\ nil) do
    options = %{
      single?: true,
      return_records?: true,
      upsert?: true,
      upsert_keys: keys,
      upsert_fields: changeset.context[:private][:upsert_fields]
    }

    with {:ok, [record]} <- bulk_create(resource, [changeset], options) do
      {:ok, record}
    end
  end

  @impl true
  def bulk_create(resource, changesets, options) do
    changesets = Enum.to_list(changesets)
    repo = Info.repo(resource)

    with :ok <- check_upsert(resource, options) do
      changesets
      |> Enum.group_by(&Enum.sort(Map.keys(&1.attributes)))
      |> Enum.each(fn {fields, changesets} ->
        on_conflict = if options[:upsert?], do: {:replace, fields}, else: :raise
        rows = Enum.map(changesets, &Map.to_list(&1.attributes))
        repo.insert_all({Info.table(resource), resource}, rows, on_conflict: on_conflict)
      end)

      if options[:return_records?] do
        {:ok, Enum.map(changesets, &created(&1, options))}
      else
        :ok
      end
    end
  rescue
    error -> {:error, Ash.Error.to_ash_error(error, __STACKTRACE__)}
  end

  # Manticore's REPLACE swaps in the whole document, so it can't keep stored values.
  defp check_upsert(resource, options) do
    keys = options[:upsert_keys]
    fields = options[:upsert_fields]

    cond do
      !options[:upsert?] ->
        :ok

      keys not in [nil, [:id]] ->
        {:error, "Manticore upserts by id only, not #{inspect(keys)}"}

      fields in [nil, :replace_all] or is_tuple(fields) ->
        :ok

      Enum.sort(fields) ==
          Enum.sort(
            Ash.Resource.Info.attribute_names(resource)
            |> Enum.to_list()
            |> List.delete(:id)
          ) ->
        :ok

      true ->
        {:error,
         "Manticore upserts replace the whole document, so they can't update only #{inspect(fields)}"}
    end
  end

  defp created(changeset, options) do
    record =
      changeset.data
      |> Map.merge(changeset.attributes)
      |> Map.update!(:__meta__, &%{&1 | state: :loaded})

    if options[:single?] do
      record
    else
      Ash.Resource.put_metadata(record, :bulk_action_ref, changeset.context.bulk_create.ref)
    end
  end

  @impl true
  def update(resource, changeset) do
    record = Map.merge(changeset.data, changeset.attributes)

    if changeset.attributes == %{} do
      {:ok, record}
    else
      changeset.data
      |> by_id(resource)
      |> Info.repo(resource).update_all(set: Map.to_list(changeset.attributes))
      |> case do
        {0, _} -> {:error, Ash.Error.Changes.StaleRecord.exception(resource: resource)}
        {_, _} -> {:ok, record}
      end
    end
  rescue
    error -> {:error, Ash.Error.to_ash_error(error, __STACKTRACE__)}
  end

  @impl true
  def destroy(resource, changeset) do
    changeset.data
    |> by_id(resource)
    |> Info.repo(resource).delete_all()
    |> case do
      {0, _} -> {:error, Ash.Error.Changes.StaleRecord.exception(resource: resource)}
      {_, _} -> :ok
    end
  rescue
    error -> {:error, Ash.Error.to_ash_error(error, __STACKTRACE__)}
  end

  defp by_id(record, resource) do
    from(row in {Info.table(resource), resource}, where: row.id == ^record.id)
  end

  @doc """
  Creates the resource's real-time table unless it exists, with a column for each attribute
  but `id`, typed by `AshManticore.DDL.column_type/1` from the attribute's storage type.
  """
  def create_table(resource) do
    columns =
      for attribute <- Ash.Resource.Info.attributes(resource) do
        type = Ash.Type.storage_type(attribute.type, attribute.constraints)
        {:add, attribute.source || attribute.name, type, []}
      end

    execute_ddl(
      resource,
      {:create_if_not_exists, Ecto.Migration.table(Info.table(resource)), columns}
    )
  end

  @doc "Drops the resource's table if it exists."
  def drop_table(resource) do
    execute_ddl(
      resource,
      {:drop_if_exists, Ecto.Migration.table(Info.table(resource)), :restrict}
    )
  end

  defp execute_ddl(resource, command) do
    repo = Info.repo(resource)

    {:ok, _logs} =
      repo.__adapter__().execute_ddl(
        Ecto.Adapter.lookup_meta(repo.get_dynamic_repo()),
        command,
        []
      )

    :ok
  end
end
