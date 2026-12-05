defmodule Flirtual.LegacyShortUUID do
  @moduledoc """
  ShortUUID as shortuuid 2.x encoded it: the reverse of 3.x and later. Every Flirtual ID uses it,
  so encode, decode and type ID fields with this module, never `ShortUUID` or `Ecto.ShortUUID`.

      iex> Flirtual.LegacyShortUUID.encode("2a162ee5-02f4-4701-9e87-72762cbce5e2")
      {:ok, "keATfB8JP2ggT7U9JZrpV9"}
  """

  @behaviour ShortUUID.Behaviour

  use Ecto.ShortUUID.Builder, encoder: __MODULE__

  @impl ShortUUID.Behaviour
  def encode(uuid) do
    with {:ok, short_uuid} <- ShortUUID.encode(uuid), do: {:ok, reverse(short_uuid)}
  end

  @impl ShortUUID.Behaviour
  def encode!(uuid) do
    case encode(uuid) do
      {:ok, short_uuid} -> short_uuid
      {:error, message} -> raise ArgumentError, message: message
    end
  end

  @impl ShortUUID.Behaviour
  def decode(short_uuid) when is_binary(short_uuid),
    do: short_uuid |> reverse() |> ShortUUID.decode()

  def decode(_), do: {:error, "Invalid input"}

  @impl ShortUUID.Behaviour
  def decode!(short_uuid) do
    case decode(short_uuid) do
      {:ok, uuid} -> uuid
      {:error, message} -> raise ArgumentError, message: message
    end
  end

  # By byte, so invalid UTF-8 reaches `ShortUUID.decode/1` to be rejected.
  defp reverse(binary),
    do: binary |> :binary.bin_to_list() |> Enum.reverse() |> :binary.list_to_bin()
end
