defmodule Flirtual.Catalog.Entries do
  @moduledoc """
  Creates a resource for each file of `packages/data` served at its own route. Creating them at
  compile time here recompiles them when `Flirtual.Catalog.Entry` changes, or the data does.
  """
  alias Flirtual.Catalog.Entry

  resources =
    for data <- Flirtual.Data.modules(),
        function_exported?(Code.ensure_loaded!(data), :endpoint, 0),
        do: {data.file(), Entry.create(data, __ENV__)}

  @resources resources

  @doc "Each served file's name and its resource."
  def resources, do: @resources
end
