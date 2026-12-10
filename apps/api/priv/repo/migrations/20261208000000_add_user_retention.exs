defmodule Flirtual.Repo.Migrations.AddUserRetention do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add :retained_until, :utc_datetime
      add :deleted_at, :utc_datetime
    end
  end
end
