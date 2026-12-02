defmodule Flirtual.Repo.Migrations.DropOldWarnColumns do
  use Ecto.Migration

  def change do
    alter table(:users) do
      remove(:shadowbanned_at, :utc_datetime)
      remove(:disabled_until_acknowledged, :boolean, null: false, default: false)
    end
  end
end
