defmodule Flirtual.Repo.Migrations.RemoveConnectionsPrivacy do
  use Ecto.Migration

  def up do
    alter table(:preferences_privacy) do
      remove :connections
    end
  end

  def down do
    alter table(:preferences_privacy) do
      add :connections, :text, null: false, default: "everyone"
    end
  end
end
