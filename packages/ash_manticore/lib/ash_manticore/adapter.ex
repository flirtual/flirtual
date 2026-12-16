defmodule AshManticore.Adapter do
  @moduledoc """
  An Ecto adapter for Manticore Search, over MyXQL's connection.

  Queries are rendered as SphinxQL by `AshManticore.SphinxQL` and sent over the text protocol,
  with their values written in. Configure a repo with it as with any SQL adapter; the options
  are MyXQL's (Manticore's MySQL port is 9306):

      defmodule MyApp.SearchRepo do
        use Ecto.Repo, otp_app: :my_app, adapter: AshManticore.Adapter
      end

  `Repo.all/2` takes `option: [max_matches: 5000, ...]`, the query's `OPTION` clause
  (https://manual.manticoresearch.com/Searching/Options).
  """

  use Ecto.Adapters.SQL, driver: :myxql

  @impl true
  def prepare(operation, query) when operation in [:all, :update_all, :delete_all] do
    statement = apply(@conn, operation, [query])
    {:nocache, {System.unique_integer([:positive]), statement}}
  end

  # Ecto writes a single struct's changes by primary key; the data layer uses
  # `update_all` and `delete_all`, whose WHERE clauses SphinxQL renders.
  @impl true
  def update(_meta, _schema_meta, _fields, _filters, _returning, _opts), do: by_query!()

  @impl true
  def delete(_meta, _schema_meta, _filters, _returning, _opts), do: by_query!()

  defp by_query! do
    raise ArgumentError, "update and delete Manticore documents with update_all and delete_all"
  end

  @impl true
  def loaders(:boolean, type), do: [&load_boolean/1, type]
  def loaders({:array, :integer}, type), do: [&load_multi/1, type]
  def loaders(_, type), do: [type]

  # https://manual.manticoresearch.com/Creating_a_table/Data_types: a bool is a one-bit
  # integer, and a multi-value attribute comes back as its values joined with commas.
  defp load_boolean(0), do: {:ok, false}
  defp load_boolean(1), do: {:ok, true}
  defp load_boolean(other), do: {:ok, other}

  defp load_multi(""), do: {:ok, []}

  defp load_multi(values) when is_binary(values) do
    values
    |> String.split(",")
    |> Enum.reduce_while({:ok, []}, fn value, {:ok, acc} ->
      case Integer.parse(value) do
        {integer, ""} -> {:cont, {:ok, [integer | acc]}}
        _ -> {:halt, :error}
      end
    end)
    |> case do
      {:ok, values} -> {:ok, Enum.reverse(values)}
      :error -> :error
    end
  end

  defp load_multi(other), do: {:ok, other}

  @impl true
  def supports_ddl_transaction?, do: false

  @impl true
  def lock_for_migrations(_meta, _opts, fun), do: fun.()
end
