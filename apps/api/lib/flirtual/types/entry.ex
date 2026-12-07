defmodule Flirtual.Types.Entry do
  @moduledoc """
  One `packages/data` entry stored as its id, given as the entry or its id. A stored id the
  data no longer has loads as nothing rather than failing the whole row.
  """
  use Ash.Type

  @impl true
  def constraints, do: [of: [type: :atom, required: true, doc: "The `Flirtual.Data` module."]]

  @impl true
  def storage_type(_), do: :text

  @impl true
  def cast_input(nil, _), do: {:ok, nil}

  def cast_input(value, constraints) do
    case get(constraints[:of], value) do
      nil -> :error
      entry -> {:ok, entry}
    end
  end

  @impl true
  def cast_stored(nil, _), do: {:ok, nil}
  def cast_stored(id, constraints) when is_binary(id), do: {:ok, constraints[:of].get(id)}
  def cast_stored(_, _), do: :error

  @impl true
  def dump_to_native(nil, _), do: {:ok, nil}

  def dump_to_native(entry, constraints) do
    case constraints[:of] do
      module when is_struct(entry, module) -> {:ok, entry.id}
      _ -> :error
    end
  end

  @doc "The `module` entry given as itself or by id, or nil when it isn't one of `module`'s."
  def get(module, id) when is_binary(id), do: module.get(id)
  def get(module, %module{} = entry), do: entry
  def get(_, _), do: nil

  # AshRest asks without constraints where it knows only the type.
  def json_schema(constraints) do
    case constraints[:of] do
      nil -> %OpenApiSpex.Schema{type: :string}
      module -> %OpenApiSpex.Schema{type: :string, enum: module.ids()}
    end
  end
end
