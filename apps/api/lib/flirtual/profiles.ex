defmodule Flirtual.Profiles do
  @moduledoc "Profiles and what they're matched on."
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain]

  rest do
    routes do
      base_route "/profiles", Flirtual.Profiles.Profile do
        get :by_user, route: "/:user_id", operation_id: "getProfile"
        patch :update, route: "/:user_id"

        patch :update_personality,
          route: "/:user_id/personality",
          operation_id: "updateProfilePersonality"

        patch :update_colors,
          route: "/:user_id/colors",
          operation_id: "updateProfileColors"

        patch :update_geolocation,
          route: "/:user_id/geolocation",
          operation_id: "updateProfileGeolocation"

        patch :update_prompts,
          route: "/:user_id/prompts",
          operation_id: "updateProfilePrompts"

        patch :update_custom_weights,
          route: "/:user_id/custom_weights",
          operation_id: "updateProfileCustomWeights"

        patch :update_advanced_filters,
          route: "/:user_id/advanced_filters",
          operation_id: "updateProfileAdvancedFilters"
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
      define :reset_colors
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
end
