defmodule Flirtual.User.Profile.Queue do
  @moduledoc "The `queues` table for code outside matchmaking; `Flirtual.Matchmaking.Queue` owns it."
  use Flirtual.Schema, primary_key: false

  schema "queues" do
    belongs_to(:profile, Flirtual.User.Profile, references: :user_id, primary_key: true)

    field(:kind, Ecto.Enum, values: [:love, :friend], primary_key: true)
    field(:computed_at, :utc_datetime_usec)
    field(:fallback_active, :boolean, default: false)
    field(:fallback_notified_at, :utc_datetime)
    field(:filters_updated_at, :utc_datetime)
    field(:exhausted_at, :utc_datetime)
    field(:undone, :boolean, default: false)
    field(:likes_count, :integer, default: 0)
    field(:passes_count, :integer, default: 0)
    field(:reset_at, :utc_datetime)
  end
end
