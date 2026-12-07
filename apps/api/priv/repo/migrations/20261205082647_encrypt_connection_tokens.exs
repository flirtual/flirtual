defmodule Flirtual.Repo.Migrations.EncryptConnectionTokens do
  @moduledoc """
  Moves connections' OAuth tokens into `encrypted_*` columns, written by the resource's own
  `:reauthorize`, and clears the plaintext ones. Those stay until a later migration drops them, since machines
  still running the previous release select them while this one deploys.
  """

  use Ecto.Migration

  import Ecto.Query

  def up do
    alter table(:connections) do
      modify :id, :uuid, default: fragment("gen_random_uuid()")
      add :encrypted_access_token, :binary
      add :encrypted_refresh_token, :binary
      modify :created_at, :utc_datetime, default: fragment("(now() AT TIME ZONE 'utc')")
      modify :updated_at, :utc_datetime, default: fragment("(now() AT TIME ZONE 'utc')")
    end

    flush()

    # Started here when the app isn't, as in a release's migrate; stopped again below.
    vault =
      case Flirtual.Vault.start_link() do
        {:ok, pid} -> pid
        {:error, {:already_started, _pid}} -> nil
      end

    from(connection in "connections",
      where: not is_nil(connection.access_token) or not is_nil(connection.refresh_token),
      select: %{
        id: type(connection.id, Ecto.UUID),
        access_token: connection.access_token,
        refresh_token: connection.refresh_token
      }
    )
    |> repo().all()
    |> Enum.each(fn %{id: id} = tokens ->
      Flirtual.Connections.Connection
      |> Ash.get!(Flirtual.LegacyShortUUID.encode!(id), authorize?: false)
      |> Ash.update!(Map.take(tokens, [:access_token, :refresh_token]),
        action: :reauthorize,
        authorize?: false
      )

      from(connection in "connections",
        where: connection.id == type(^id, Ecto.UUID)
      )
      |> repo().update_all(set: [access_token: nil, refresh_token: nil])
    end)

    if vault, do: GenServer.stop(vault)
  end

  def down do
    alter table(:connections) do
      modify :id, :uuid, default: nil
      modify :updated_at, :utc_datetime, default: nil
      modify :created_at, :utc_datetime, default: nil
      remove :encrypted_refresh_token
      remove :encrypted_access_token
    end
  end
end
