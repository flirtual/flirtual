defmodule Flirtual.Repo.Migrations.AddProfileAdvancedFiltersPrimaryKey do
  use Ecto.Migration

  # The unique index over every column becomes the primary key the Ash resource declares.
  def up do
    execute """
    alter table profile_advanced_filters
      add constraint profile_advanced_filters_pkey
      primary key using index profile_advanced_filters_profile_id_kind_category_value_index
    """
  end

  def down do
    execute "alter table profile_advanced_filters drop constraint profile_advanced_filters_pkey"

    create unique_index(:profile_advanced_filters, [:profile_id, :kind, :category, :value])
  end
end
