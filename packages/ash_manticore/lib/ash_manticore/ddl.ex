defmodule AshManticore.DDL do
  @moduledoc """
  Renders Ecto migration commands as Manticore real-time table DDL.

  Only creating and dropping tables is supported. A column's type is either a Manticore type
  (`:bigint`, `:int`, `:bool`, `:float`, `:string`, `:text`, `:timestamp`, `:multi`,
  `:multi64`, `:json`) or the Ecto type it stores (`:integer` is `bigint`, `:boolean` is
  `bool`, `{:array, :integer}` is `multi64`). Manticore always adds the `id bigint` document
  id, so an `:id` column is left out.

  See https://manual.manticoresearch.com/Creating_a_table/Data_types and
  https://manual.manticoresearch.com/Creating_a_table/Local_tables/Real-time_table.
  """

  import AshManticore.SphinxQL, only: [quote_name: 1]

  alias Ecto.Migration.Table

  @manticore_types ~w(bigint int bool float string text timestamp multi multi64 json)a
  @ecto_types %{
    :integer => :bigint,
    :id => :bigint,
    :boolean => :bool,
    :float => :float,
    :string => :string,
    {:array, :integer} => :multi64
  }

  def execute_ddl({command, %Table{} = table, columns})
      when command in [:create, :create_if_not_exists] do
    if_not_exists = if command == :create_if_not_exists, do: " IF NOT EXISTS", else: ""

    columns =
      for {:add, name, type, _opts} <- columns, name != :id do
        [quote_name(name), " ", Atom.to_string(column_type(type))]
      end

    [
      [
        "CREATE TABLE",
        if_not_exists,
        " ",
        quote_name(table.name),
        " (",
        Enum.intersperse(columns, ", "),
        ") type='rt'"
      ]
    ]
  end

  def execute_ddl({command, %Table{} = table, _mode}) when command in [:drop, :drop_if_exists] do
    if_exists = if command == :drop_if_exists, do: " IF EXISTS", else: ""
    [["DROP TABLE", if_exists, " ", quote_name(table.name)]]
  end

  def execute_ddl(command) do
    raise ArgumentError, "Manticore data layer can't run #{inspect(command)}"
  end

  @doc "The Manticore column type for a Manticore or Ecto type."
  def column_type(type) when type in @manticore_types, do: type

  def column_type(type) do
    case Map.fetch(@ecto_types, type) do
      {:ok, column_type} -> column_type
      :error -> raise ArgumentError, "no Manticore column type for #{inspect(type)}"
    end
  end
end
