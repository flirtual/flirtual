defmodule Flirtual.Repo.Migrations.RequirePreferencesNsfw do
  @moduledoc "Sign-up left `nsfw` unset, which the search index refuses; unset means off."

  use Ecto.Migration

  def up do
    execute "update preferences set nsfw = false where nsfw is null"

    alter table(:preferences) do
      modify :nsfw, :boolean, null: false, default: false
    end
  end

  def down do
    alter table(:preferences) do
      modify :nsfw, :boolean, null: true, default: nil
    end
  end
end
