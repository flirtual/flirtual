defmodule Flirtual.User.Profile.Policy do
  use Flirtual.Policy, reference_key: :profile

  alias Flirtual.Entitlement
  alias Flirtual.Timezones
  alias Flirtual.User
  alias Flirtual.User.Profile

  # Any user can read any other user's profile.
  def authorize(:read, _, _), do: true

  @own_actions [
    :update
  ]

  def authorize(
        action,
        %Plug.Conn{
          assigns: %{
            session: %{
              user_id: user_id
            }
          }
        },
        %Profile{
          user_id: user_id
        }
      )
      when action in @own_actions,
      do: true

  def authorize(
        :update_colors,
        %Plug.Conn{
          assigns: %{
            session: %{
              user: %User{
                id: user_id,
                entitlements: entitlements
              }
            }
          }
        },
        %Profile{
          user_id: user_id
        }
      ),
      do: Entitlement.premium?(entitlements)

  # Any other action, or credentials are disallowed.
  def authorize(_, _, _), do: false

  @tag_fields Profile.tag_fields()
  @personality_keys [:openness, :conscientiousness, :agreeableness]
  @nsfw_keys [:domsub]
  @connection_keys [:vrchat, :discord, :facetime]

  @own_property_keys [
                       :country,
                       :timezone,
                       :longitude,
                       :latitude,
                       :preferences,
                       :custom_weights,
                       :advanced_filters,
                       :updated_at
                     ] ++ @personality_keys ++ @nsfw_keys ++ @connection_keys

  def transform(
        :timezone,
        %Plug.Conn{
          assigns: %{
            session: %{
              user_id: user_id
            }
          }
        },
        %Profile{
          user_id: user_id,
          timezone: timezone
        }
      )
      when not is_nil(timezone),
      do: Timezones.resolve(timezone) || timezone

  def transform(
        key,
        %Plug.Conn{
          assigns: %{
            session: %{
              user_id: user_id
            }
          }
        },
        %Profile{
          user_id: user_id
        } = profile
      )
      when key in @own_property_keys,
      do: profile[key]

  # Any user can view this profile's country if their
  # country privacy setting is set to everyone.
  def transform(
        :country,
        _,
        %Profile{
          user: %User{
            preferences: %User.Preferences{
              privacy: %User.Preferences.Privacy{
                country: :everyone
              }
            }
          }
        } = profile
      ),
      do: profile.country

  def transform(
        :country,
        _,
        %Profile{
          user: %User{
            relationship: %User.Relationship{
              matched: true
            },
            preferences: %User.Preferences{
              privacy: %User.Preferences.Privacy{
                country: :matches
              }
            }
          }
        } = profile
      ),
      do: profile.country

  def transform(
        key,
        _,
        %Profile{
          user: %User{
            relationship: %User.Relationship{
              matched: true
            }
          }
        } = profile
      )
      when key in @connection_keys,
      do: profile[key]

  def transform(
        key,
        %Plug.Conn{
          assigns: %{
            session: session
          }
        },
        profile
      )
      when key in @connection_keys do
    if :moderator in session.user.tags, do: profile[key], else: nil
  end

  # Any user can view this profile's personality trait
  # if their personality privacy setting is set to everyone.
  def transform(
        key,
        _,
        %Profile{
          user: %User{
            preferences: %User.Preferences{
              privacy: %User.Preferences.Privacy{
                personality: :everyone
              }
            }
          }
        } = profile
      )
      when key in @personality_keys do
    Profile.fuzz_personality_key(profile, key)
  end

  def transform(
        key,
        _,
        %Profile{
          user: %User{
            relationship: %User.Relationship{
              matched: true
            },
            preferences: %User.Preferences{
              privacy: %User.Preferences.Privacy{
                personality: :matches
              }
            }
          }
        } = profile
      )
      when key in @personality_keys do
    Profile.fuzz_personality_key(profile, key)
  end

  def transform(
        field,
        %Plug.Conn{
          assigns: %{
            session: %{
              user: %User{} = me
            }
          }
        },
        %Profile{
          user: %User{
            relationship: %User.Relationship{
              matched: matched
            },
            preferences: %User.Preferences{} = preferences
          }
        } = profile
      )
      when field in @tag_fields do
    tags = Map.fetch!(profile, field)

    cond do
      me.id === profile.user_id -> tags
      field == :kinks and not (me.preferences.nsfw and preferences.nsfw) -> []
      visible_to_others?(field, preferences.privacy, matched) -> tags
      true -> []
    end
  end

  def transform(
        key,
        %Plug.Conn{
          assigns: %{
            session: %{
              user: %User{
                preferences: %User.Preferences{
                  nsfw: true
                }
              }
            }
          }
        },
        %Profile{
          user: %User{
            preferences: %User.Preferences{
              nsfw: true,
              privacy: %User.Preferences.Privacy{
                kinks: :everyone
              }
            }
          }
        } = profile
      )
      when key in @nsfw_keys,
      do: profile[key]

  def transform(
        key,
        %Plug.Conn{
          assigns: %{
            session: %{
              user: %User{
                preferences: %User.Preferences{
                  nsfw: true
                }
              }
            }
          }
        },
        %Profile{
          user: %User{
            relationship: %User.Relationship{
              matched: true
            },
            preferences: %User.Preferences{
              nsfw: true,
              privacy: %User.Preferences.Privacy{
                kinks: :matches
              }
            }
          }
        } = profile
      )
      when key in @nsfw_keys,
      do: profile[key]

  def transform(:images, conn, %Profile{images: images} = profile) when is_list(images) do
    conn
    |> visible_images(profile)
    |> then(
      &Flirtual.Policy.transform(conn, &1, reference_key: :profile, reference_value: profile)
    )
  end

  @moderator_property_keys [
    :preferences
  ]

  def transform(
        key,
        %Plug.Conn{
          assigns: %{
            session: session
          }
        },
        %Profile{} = profile
      )
      when key in @moderator_property_keys do
    if :moderator in session.user.tags, do: profile[key], else: nil
  end

  def transform(key, _, _) when key in @own_property_keys, do: nil

  if Mix.env() == :dev do
    defp visible_images(_, profile), do: profile.images
  else
    defp visible_images(%Plug.Conn{assigns: %{session: %{user: %User{} = user}}}, profile)
         when user.id == profile.user_id,
         do: profile.images

    defp visible_images(%Plug.Conn{assigns: %{session: %{user: %User{} = user}}}, profile) do
      if :moderator in user.tags, do: profile.images, else: processed_images(profile)
    end

    defp visible_images(_, profile), do: processed_images(profile)

    defp processed_images(profile), do: Enum.filter(profile.images, & &1.external_id)
  end

  defp visible_to_others?(:kinks, privacy, matched), do: visible?(privacy.kinks, matched)

  defp visible_to_others?(:sexualities, privacy, matched),
    do: visible?(privacy.sexuality, matched)

  defp visible_to_others?(_field, _privacy, _matched), do: true

  defp visible?(:everyone, _matched), do: true
  defp visible?(:matches, matched), do: matched
  defp visible?(_, _matched), do: false
end
