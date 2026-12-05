defmodule Flirtual.Vault do
  @moduledoc """
  Encrypts secrets at rest, such as the OAuth tokens on `Flirtual.Connections.Connection`.

  The key is derived from the endpoint's `secret_key_base`, so a deployment needs no secret of
  its own for it. Rotating `secret_key_base` makes what was stored before unreadable.
  """
  use Cloak.Vault, otp_app: :flirtual

  alias Plug.Crypto.KeyGenerator

  @impl GenServer
  def init(config) do
    key =
      :flirtual
      |> Application.fetch_env!(FlirtualWeb.Endpoint)
      |> Keyword.fetch!(:secret_key_base)
      |> KeyGenerator.generate("Flirtual.Vault", length: 32)

    {:ok,
     Keyword.put(config, :ciphers,
       default: {Cloak.Ciphers.AES.GCM, tag: "AES.GCM.V1", key: key, iv_length: 12}
     )}
  end
end
