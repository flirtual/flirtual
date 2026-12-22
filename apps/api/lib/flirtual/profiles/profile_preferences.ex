defmodule Flirtual.Profiles.ProfilePreferences do
  @moduledoc "Who a profile is looking for, readable by its owner and by moderators."
  use Ash.Resource,
    domain: Flirtual.Profiles,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.Profiles.{Changes, Validations}
  alias Flirtual.Types.Entries

  postgres do
    table "profile_preferences"
    repo Flirtual.Repo
    migration_types agemin: :integer, agemax: :integer

    references do
      reference :profile, on_delete: :delete, match_type: :full
    end
  end

  actions do
    defaults [:read, :create]

    update :update do
      description "Change who the profile is looking for."
      require_atomic? false
      accept [:agemin, :agemax, :genders]

      argument :required, {:array, :atom} do
        description "Fields the form requires, which must have a value afterwards."
        default []
        constraints items: [one_of: [:agemin, :agemax, :genders]]
      end

      validate compare(:agemin, greater_than_or_equal_to: 18, less_than_or_equal_to: 128)
      validate compare(:agemax, greater_than_or_equal_to: 18, less_than_or_equal_to: 128)
      validate {Validations.Count, field: :genders, required?: true, max: 3}
      validate Flirtual.Validations.Required

      change {Flirtual.Changes.RecomputeVisibility, owner: :profile_id}
      change Changes.FlagNarrowAgeRange

      emit Flirtual.Accounts.Signals, :user_changed, fields: [user_id: :profile_id]
      emit Flirtual.Profiles.Signals, :filters_changed, fields: [user_id: :profile_id]
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if {Flirtual.Checks.SelfOrModerator, owner: :profile_id}
    end

    policy action(:update) do
      description "the profile's owner"
      authorize_if expr(profile_id == ^actor(:id))
    end

    policy action([:create]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :agemin, :integer, public?: true
    attribute :agemax, :integer, public?: true

    attribute :genders, Entries,
      constraints: [of: Flirtual.Data.Gender],
      allow_nil?: false,
      default: [],
      public?: true

    attribute :kinks, Entries,
      constraints: [of: Flirtual.Data.Kink],
      allow_nil?: false,
      default: [],
      public?: true
  end

  relationships do
    belongs_to :profile, Flirtual.Profiles.Profile do
      attribute_type Flirtual.LegacyShortUUID
      destination_attribute :user_id
      primary_key? true
      allow_nil? false
      attribute_public? true
    end
  end
end
