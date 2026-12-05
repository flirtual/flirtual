defmodule AshShortUUID.Test.PrefixedID do
  @moduledoc false
  # IDs with a `usr_` prefix, as shortuuid's README allows. The type is its own encoder.
  @behaviour ShortUUID.Behaviour

  use AshShortUUID, encoder: __MODULE__

  @impl ShortUUID.Behaviour
  def encode(uuid),
    do: with({:ok, short_uuid} <- ShortUUID.encode(uuid), do: {:ok, "usr_" <> short_uuid})

  @impl ShortUUID.Behaviour
  def encode!(uuid), do: "usr_" <> ShortUUID.encode!(uuid)
  @impl ShortUUID.Behaviour
  def decode("usr_" <> short_uuid), do: ShortUUID.decode(short_uuid)
  def decode(_), do: {:error, "Invalid input"}
  @impl ShortUUID.Behaviour
  def decode!("usr_" <> short_uuid), do: ShortUUID.decode!(short_uuid)
end
