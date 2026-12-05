defmodule Flirtual.User.Profile.AdvancedFilter do
  @moduledoc "The Ecto view of `Flirtual.Profiles.AdvancedFilter`, for the profile JSON."
  use Flirtual.Schema, primary_key: false

  @derive {Jason.Encoder, only: [:kind, :category, :value]}

  schema "profile_advanced_filters" do
    belongs_to(:profile, Flirtual.User.Profile, references: :user_id)

    field(:kind, Ecto.Enum, values: [:include, :exclude])
    field(:category, Ecto.Enum, values: Flirtual.Profiles.AdvancedFilter.categories())
    field(:value, :string)

    timestamps(updated_at: false)
  end
end
