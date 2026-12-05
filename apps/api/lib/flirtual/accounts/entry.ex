defmodule Flirtual.Accounts.Entry do
  @moduledoc """
  One `packages/data` entry stored as its id, loaded the way `Flirtual.Entry` loads it: an id the
  data no longer has loads as nothing.
  """
  use Ash.Type

  @impl true
  def constraints, do: [of: [type: :atom, required: true, doc: "The `Flirtual.Data` module."]]

  @impl true
  def storage_type(_), do: :text

  @impl true
  def cast_input(value, constraints), do: Flirtual.Entry.cast(value, constraints[:of])

  @impl true
  def cast_stored(id, constraints), do: Flirtual.Entry.load(id, nil, constraints[:of])

  @impl true
  def dump_to_native(entry, constraints), do: Flirtual.Entry.dump(entry, nil, constraints[:of])

  # AshJsonApi asks without constraints for filter inputs.
  def json_schema(constraints) do
    case constraints[:of] do
      nil -> %OpenApiSpex.Schema{type: :string}
      module -> %OpenApiSpex.Schema{type: :string, enum: module.ids()}
    end
  end

  def graphql_type(_), do: :data_entry
end
