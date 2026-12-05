defmodule Flirtual.Accounts.Entries do
  @moduledoc """
  A list of `packages/data` entries stored as their ids, loaded the way `Flirtual.Entries` loads
  them for the Ecto schemas: in display order, without ids the data no longer has.
  """
  use Ash.Type

  alias Flirtual.Accounts.Entry

  @impl true
  def constraints, do: [of: [type: :atom, required: true, doc: "The `Flirtual.Data` module."]]

  @impl true
  def storage_type(_), do: {:array, :text}

  @impl true
  def cast_input(nil, _), do: {:ok, []}
  def cast_input(values, constraints), do: Flirtual.Entries.cast(values, constraints[:of])

  @impl true
  def cast_stored(ids, constraints), do: Flirtual.Entries.load(ids, nil, constraints[:of])

  @impl true
  def dump_to_native(nil, _), do: {:ok, nil}

  def dump_to_native(entries, constraints),
    do: Flirtual.Entries.dump(entries, nil, constraints[:of])

  def json_schema(constraints),
    do: %OpenApiSpex.Schema{type: :array, items: Entry.json_schema(constraints)}

  def graphql_type(_),
    do: %Absinthe.Blueprint.TypeReference.List{
      of_type: %Absinthe.Blueprint.TypeReference.NonNull{of_type: :data_entry}
    }
end
