defmodule Flirtual.Vault do
  @moduledoc """
  Encrypts `AshCloak` attributes with `Ecto.Encrypted` (AES-256-GCM). Each resource has its own
  vault, `use`ing this one with a purpose; its key is the HMAC-SHA256 of the secret with that
  purpose, so a value copied to another resource's column doesn't decrypt there.

  Secrets come from `ENCRYPTION_KEY`, which encrypts, and `PREVIOUS_ENCRYPTION_KEYS`, which only
  decrypt, so a key can be rotated. Never rename a purpose.
  """

  defmacro __using__(options) do
    purpose = Keyword.fetch!(options, :purpose)

    quote do
      def encrypt!(plaintext), do: Flirtual.Vault.encrypt!(unquote(purpose), plaintext)
      def decrypt!(ciphertext), do: Flirtual.Vault.decrypt!(unquote(purpose), ciphertext)
    end
  end

  def encrypt!(purpose, plaintext), do: Ecto.Encrypted.encrypt(keys(purpose), plaintext)

  def decrypt!(purpose, ciphertext) do
    case Ecto.Encrypted.decrypt(keys(purpose), ciphertext) do
      {:ok, plaintext} -> plaintext
      :error -> raise ArgumentError, "can't decrypt a value stored for #{purpose}"
    end
  end

  defp keys(purpose) do
    for secret <- Application.fetch_env!(:flirtual, __MODULE__)[:keys] do
      key = :crypto.mac(:hmac, :sha256, secret, purpose)
      tag = :sha256 |> :crypto.hash(key) |> binary_part(0, 4) |> Base.encode16(case: :lower)
      %{tag: tag, cipher: :aes_256_gcm, key: key}
    end
  end
end
