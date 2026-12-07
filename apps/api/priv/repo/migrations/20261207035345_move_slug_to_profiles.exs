defmodule Flirtual.Repo.Migrations.MoveSlugToProfiles do
  @moduledoc "Moves each user's slug onto their profile, the handle in its link."

  use Ecto.Migration

  def up do
    alter table(:profiles) do
      add :slug, :citext
    end

    execute "update profiles set slug = users.slug from users where users.id = profiles.user_id"

    create unique_index(:profiles, [:slug], name: "profiles_slug_index")

    drop_if_exists unique_index(:users, [:slug], name: "users_slug_index")

    alter table(:users) do
      remove :slug
    end
  end
end
