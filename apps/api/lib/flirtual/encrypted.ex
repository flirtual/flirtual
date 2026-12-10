defmodule Flirtual.Encrypted do
  use Ecto.ParameterizedType

  @impl true
  def init(opts), do: Keyword.fetch!(opts, :purpose)

  @impl true
  def type(_purpose), do: :binary

  @impl true
  def cast(nil, _purpose), do: {:ok, nil}
  def cast(value, _purpose) when is_binary(value), do: {:ok, value}
  def cast(_value, _purpose), do: :error

  @impl true
  def dump(nil, _dumper, _purpose), do: {:ok, nil}
  def dump(value, _dumper, purpose) when is_binary(value), do: {:ok, encrypt(value, purpose)}
  def dump(_value, _dumper, _purpose), do: :error

  @impl true
  def load(nil, _loader, _purpose), do: {:ok, nil}
  def load(value, _loader, purpose) when is_binary(value), do: load(value, purpose)
  def load(_value, _loader, _purpose), do: :error

  @impl true
  def embed_as(_format, _purpose), do: :dump

  @impl true
  def equal?(a, b, _purpose), do: a == b

  def load(<<1, 8, tag::binary-size(8), _::binary>> = value, purpose) do
    case Base.decode16(tag, case: :lower) do
      {:ok, _} -> decrypt(value, purpose)
      :error -> {:ok, value}
    end
  end

  def load(value, _purpose) when is_binary(value), do: {:ok, value}

  def encrypt(value, purpose), do: Ecto.Encrypted.encrypt(keys(purpose), value)

  def decrypt(value, purpose), do: Ecto.Encrypted.decrypt(keys(purpose), value)

  def prefix(purpose) do
    [%{tag: tag} | _] = keys(purpose)
    <<1, byte_size(tag), tag::binary>>
  end

  defp keys(purpose) do
    for secret <- Application.fetch_env!(:flirtual, __MODULE__)[:keys] do
      key = :crypto.mac(:hmac, :sha256, secret, purpose)
      tag = :sha256 |> :crypto.hash(key) |> binary_part(0, 4) |> Base.encode16(case: :lower)
      %{tag: tag, cipher: :aes_256_gcm, key: key}
    end
  end
end
