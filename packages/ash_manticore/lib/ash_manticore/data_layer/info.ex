defmodule AshManticore.DataLayer.Info do
  @moduledoc "Introspection for `AshManticore.DataLayer` resources."

  alias Spark.Dsl.Extension

  @doc "The repo the resource is stored through."
  def repo(resource), do: Extension.get_opt(resource, [:manticore], :repo, nil, true)

  @doc "The table the resource is stored in."
  def table(resource), do: Extension.get_opt(resource, [:manticore], :table, nil, true)
end
