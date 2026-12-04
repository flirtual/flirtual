defmodule FlirtualWeb.ProfileJSON do
  @moduledoc """
  A profile as the API sends it, from the `Flirtual.Accounts.Profile` the viewer read.

  Its associations are not Ash resources yet, so they come from the profile the legacy
  `Flirtual.Policy.transform/2` already filtered.
  """

  alias Flirtual.Accounts.Profile

  # Wire key, then the field it comes from.
  @fields [
    display_name: :display_name,
    biography: :biography,
    new: :new,
    domsub: :domsub,
    monopoly: :monopoly,
    country: :country,
    relationships: :relationship_types,
    openness: :openness,
    conscientiousness: :conscientiousness,
    agreeableness: :agreeableness,
    genders: :genders,
    sexualities: :sexualities,
    interests: :interests,
    games: :games,
    platforms: :platforms,
    kinks: :kinks,
    languages: :languages,
    timezone: :timezone,
    longitude: :longitude,
    latitude: :latitude,
    custom_interests: :custom_interests,
    vrchat: :vrchat,
    vrchat_name: :vrchat_name,
    discord: :discord,
    facetime: :facetime,
    playlist: :playlist,
    color_1: :color_1,
    color_2: :color_2,
    updated_at: :updated_at
  ]

  @associations [:preferences, :custom_weights, :advanced_filters, :images, :prompts]

  # Clients read every tag list, so a hidden one goes out empty rather than missing.
  @empty_when_hidden [:sexualities, :kinks]

  @doc "The calculations `render/2` needs loaded."
  def load, do: [:openness, :conscientiousness, :agreeableness, :timezone]

  def render(%Profile{} = profile, legacy_profile) do
    fields =
      Enum.map(@fields, fn {key, field} -> {key, visible(key, Map.fetch!(profile, field))} end)

    associations = Enum.map(@associations, &{&1, Map.get(legacy_profile, &1)})

    for {key, value} <- fields ++ associations, not is_nil(value), into: %{}, do: {key, value}
  end

  defp visible(key, %Ash.ForbiddenField{}) when key in @empty_when_hidden, do: []
  defp visible(_key, %Ash.ForbiddenField{}), do: nil
  defp visible(_key, value), do: value
end
