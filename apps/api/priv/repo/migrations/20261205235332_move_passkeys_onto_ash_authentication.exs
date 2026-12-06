defmodule Flirtual.Repo.Migrations.MovePasskeysOntoAshAuthentication do
  @moduledoc """
  AshAuthentication keeps a passkey's public key as CBOR in `public_key`, and counts its
  signatures; each key moves over from the Erlang terms in `cose_key`, which stays until the
  old controllers are gone.
  """
  use Ecto.Migration

  def up do
    alter table(:user_passkeys) do
      add :public_key, :binary
      add :sign_count, :bigint, null: false, default: 0
      add :last_used_at, :utc_datetime_usec
      modify :cose_key, :binary, null: true
    end

    flush()

    %{rows: rows} = repo().query!("select id, cose_key from user_passkeys")

    for [id, cose_key] <- rows do
      {:ok, public_key} =
        Ash.Type.dump_to_native(
          AshAuthentication.Strategy.WebAuthn.CoseKey,
          :erlang.binary_to_term(cose_key, [:safe]),
          []
        )

      repo().query!("update user_passkeys set public_key = $1 where id = $2", [public_key, id])
    end

    alter table(:user_passkeys) do
      modify :public_key, :binary, null: false
    end
  end
end
