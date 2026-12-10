defmodule Flirtual.Repo.Migrations.AddUserPreviousPhoneNumber do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add(:previous_phone_number, :string)
    end
  end
end
