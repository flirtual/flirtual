defmodule Flirtual.Profiles do
  @moduledoc "Profiles and what they're matched on."
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain, Ash.Policy.Authorizer]

  rest do
    routes do
      base_route "/profiles", Flirtual.Profiles.Profile do
        get :by_reference, route: "/:profile_id", operation_id: "getProfile"
        patch :update, route: "/:profile_id", read_action: :by_reference
        get :personality, route: "/:profile_id/personality", operation_id: "getProfilePersonality"

        patch :set_personality,
          route: "/:profile_id/personality",
          operation_id: "updateProfilePersonality"

        patch :update_colors,
          route: "/:profile_id/colors",
          read_action: :by_reference,
          answer: [:color_1, :color_2]

        patch :update_geolocation,
          route: "/:profile_id/geolocation",
          read_action: :by_reference,
          answer: [:latitude, :longitude, :timezone]

        patch :update_prompts,
          route: "/:profile_id/prompts",
          read_action: :by_reference,
          body: :prompts,
          answer: :prompts

        patch :update_custom_weights,
          route: "/:profile_id/custom-weights",
          read_action: :by_reference,
          body: :custom_weights,
          answer: :custom_weights

        patch :update_advanced_filters,
          route: "/:profile_id/advanced-filters",
          read_action: :by_reference,
          body: :advanced_filters,
          answer: :advanced_filters
      end

      base_route "/profiles", Flirtual.Profiles.ProfilePreferences do
        patch :update, route: "/:profile_id/preferences"
      end
    end
  end

  resources do
    resource Flirtual.Profiles.Profile do
      define :get_profile, action: :by_user, args: [:user_id]
      define :update_profile, action: :update
      define :update_personality
      define :update_colors
      define :reset_premium_settings
      define :update_geolocation, args: [:longitude, :latitude]
      define :update_prompts, args: [:prompts]
      define :update_custom_weights, args: [:custom_weights]
      define :update_advanced_filters, args: [:advanced_filters]
      define :matching_changed, args: [:user_id]
    end

    resource Flirtual.Profiles.Prompt

    resource Flirtual.Profiles.ProfilePreferences do
      define :update_preferences, action: :update
    end

    resource Flirtual.Profiles.CustomWeights
    resource Flirtual.Profiles.AdvancedFilter
  end

  policies do
    # A banned user still reads their own profile, which the app links them by. Reading one is
    # up to whether they may read its user, and `User` lets a banned user read only themselves.
    policy always() do
      authorize_if {Flirtual.Checks.ActorNotBanned,
                    allow_banned: [{Flirtual.Profiles.Profile, :read}]}
    end
  end
end
