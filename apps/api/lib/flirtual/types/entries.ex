defmodule Flirtual.Types.Entries do
  @moduledoc """
  A list of `packages/data` entries stored as their ids, given as entries or ids and loaded in
  display order. A stored id the data no longer has is dropped rather than failing the whole
  row, and so is one stored twice.
  """
  use Ash.Type

  alias Flirtual.Types.Entry

  @impl true
  def constraints, do: [of: [type: :atom, required: true, doc: "The `Flirtual.Data` module."]]

  @impl true
  def storage_type(_), do: {:array, :text}

  @impl true
  def cast_input(nil, _), do: {:ok, []}

  def cast_input(values, constraints) when is_list(values) do
    values
    |> Enum.reduce_while([], fn value, entries ->
      case Entry.get(constraints[:of], value) do
        nil -> {:halt, :error}
        entry -> {:cont, [entry | entries]}
      end
    end)
    |> case do
      :error -> :error
      entries -> {:ok, entries |> Enum.uniq_by(& &1.id) |> Flirtual.Order.sort()}
    end
  end

  def cast_input(_, _), do: :error

  @impl true
  def cast_stored(nil, _), do: {:ok, []}

  def cast_stored(ids, constraints) when is_list(ids) do
    module = constraints[:of]

    {:ok,
     ids
     |> Enum.uniq()
     |> Enum.map(&module.get/1)
     |> Enum.reject(&is_nil/1)
     |> Flirtual.Order.sort()}
  end

  def cast_stored(_, _), do: :error

  @impl true
  def dump_to_native(nil, _), do: {:ok, nil}

  def dump_to_native(entries, constraints) when is_list(entries) do
    entries
    |> Enum.reduce_while([], fn entry, ids ->
      case Entry.get(constraints[:of], entry) do
        nil -> {:halt, :error}
        %{id: id} -> {:cont, [id | ids]}
      end
    end)
    |> case do
      :error -> :error
      ids -> {:ok, ids |> Enum.reverse() |> Enum.uniq()}
    end
  end

  def dump_to_native(_, _), do: :error

  def json_schema(constraints),
    do: %OpenApiSpex.Schema{type: :array, items: Entry.json_schema(constraints)}
end
