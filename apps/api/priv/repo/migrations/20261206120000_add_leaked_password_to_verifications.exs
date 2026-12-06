defmodule Flirtual.Repo.Migrations.AddLeakedPasswordToVerifications do
  use Ecto.Migration

  def change do
    alter table(:verifications) do
      add :leaked_password, :boolean, null: false, default: false
    end
  end
end
