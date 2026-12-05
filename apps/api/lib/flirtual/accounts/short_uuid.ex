defmodule Flirtual.Accounts.ShortUUID do
  @moduledoc """
  Ids as the API sends them: ShortUUID text over Postgres `uuid` columns, in the encoding
  `Flirtual.LegacyShortUUID` gives the Ecto schemas.
  """
  use Ash.Type

  alias Flirtual.LegacyShortUUID

  @impl true
  def storage_type(_), do: :uuid

  @impl true
  def cast_input(nil, _), do: {:ok, nil}
  def cast_input(value, _), do: LegacyShortUUID.cast(value)

  @impl true
  def cast_stored(nil, _), do: {:ok, nil}
  def cast_stored(value, _), do: LegacyShortUUID.load(value)

  @impl true
  def dump_to_native(nil, _), do: {:ok, nil}
  def dump_to_native(value, _), do: LegacyShortUUID.dump(value)

  def json_schema(_), do: %OpenApiSpex.Schema{type: :string, pattern: "^[0-9A-Za-z]{22}$"}

  def graphql_type(_), do: :id
  def graphql_input_type(_), do: :id
end
