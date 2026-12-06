defmodule Flirtual.Types.Inet do
  @moduledoc "An IP address: Postgres `inet`, held as its string."
  use Ash.Type

  @impl true
  def storage_type(_constraints), do: :inet

  @impl true
  def cast_input(nil, _constraints), do: {:ok, nil}

  def cast_input(value, _constraints) do
    with {:ok, inet} <- EctoNetwork.INET.cast(value), do: {:ok, to_string(inet)}
  end

  @impl true
  def cast_stored(nil, _constraints), do: {:ok, nil}
  def cast_stored(%Postgrex.INET{} = inet, _constraints), do: {:ok, to_string(inet)}
  def cast_stored(_value, _constraints), do: :error

  @impl true
  def dump_to_native(nil, _constraints), do: {:ok, nil}
  def dump_to_native(value, _constraints), do: EctoNetwork.INET.cast(value)
end
