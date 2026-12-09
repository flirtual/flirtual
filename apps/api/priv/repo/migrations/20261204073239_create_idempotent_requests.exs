defmodule Flirtual.Repo.Migrations.CreateIdempotentRequests do
  use Ecto.Migration

  def change do
    create table(:idempotent_requests, primary_key: false, modifiers: "UNLOGGED") do
      add(:key, :binary, primary_key: true)
      add(:fingerprint, :binary, null: false)
      add(:status, :integer)
      add(:content_type, :text)
      add(:body, :binary)
      add(:created_at, :utc_datetime, null: false)
    end

    create(index(:idempotent_requests, [:created_at]))
  end
end
