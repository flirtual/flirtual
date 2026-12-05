defmodule Flirtual.User.Profile.Prospect do
  @moduledoc "The `prospects` table for code outside matchmaking; `Flirtual.Matchmaking.Prospect` owns it."
  use Flirtual.Schema

  schema "prospects" do
    belongs_to(:profile, Flirtual.User.Profile, references: :user_id)
    belongs_to(:target, Flirtual.User.Profile, references: :user_id)

    field(:kind, Ecto.Enum, values: [:love, :friend])
    field(:position, :integer)
    field(:score, :float, default: 0.0)
    field(:fallback, :boolean, default: false)
    field(:completed_at, :utc_datetime_usec)

    timestamps(updated_at: false)
  end
end
