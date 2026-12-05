defmodule AshShortUUID.Test.PrefixedEncoder do
  @moduledoc false
  # IDs with a `usr_` prefix, as shortuuid's README allows.
  @behaviour ShortUUID.Behaviour

  @impl true
  def encode(uuid),
    do: with({:ok, short_uuid} <- ShortUUID.encode(uuid), do: {:ok, "usr_" <> short_uuid})

  @impl true
  def encode!(uuid), do: "usr_" <> ShortUUID.encode!(uuid)
  @impl true
  def decode("usr_" <> short_uuid), do: ShortUUID.decode(short_uuid)
  def decode(_), do: {:error, "Invalid input"}
  @impl true
  def decode!("usr_" <> short_uuid), do: ShortUUID.decode!(short_uuid)
  @impl true
  def __shortuuid__, do: ShortUUID.__shortuuid__()
end

defmodule AshShortUUID.Test.PrefixedID do
  @moduledoc false
  use Ecto.ShortUUID.Builder, encoder: AshShortUUID.Test.PrefixedEncoder
end
