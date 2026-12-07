defmodule Flirtual.Repo.Migrations.DropSessionTransfers do
  @moduledoc "Session transfers are signed tokens now (`Flirtual.Accounts.SessionTransfer`)."
  use Ecto.Migration

  def up do
    drop table(:session_transfers)
  end

  def down do
    create table(:session_transfers, primary_key: false) do
      add(:id, :uuid, primary_key: true)

      add(:session_id, references(:tokens, column: :jti, type: :text, on_delete: :delete_all),
        null: false
      )

      add(:hashed_token, :binary, null: false)
      add(:expire_at, :utc_datetime, null: false)
      add(:created_at, :utc_datetime, null: false)
    end

    create(unique_index(:session_transfers, [:hashed_token]))
    create(index(:session_transfers, [:expire_at]))
  end
end
