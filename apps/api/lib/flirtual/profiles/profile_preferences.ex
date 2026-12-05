defmodule Flirtual.Profiles.ProfilePreferences do
  @moduledoc "Who a profile is looking for, readable by its owner and by moderators."
  use Ash.Resource,
    domain: Flirtual.Profiles,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.Types.Entries

  postgres do
    table "profile_preferences"
    repo Flirtual.Repo
    migration_types agemin: :integer, agemax: :integer
    migration_defaults genders: "[]", kinks: "[]"

    references do
      reference :profile, on_delete: :delete, match_type: :full
    end
  end

  actions do
    defaults [:read]
  end

  policies do
    policy action_type(:read) do
      authorize_if {Flirtual.Checks.SelfOrModerator, owner: :profile_id}
    end
  end

  attributes do
    attribute :agemin, :integer, public?: true
    attribute :agemax, :integer, public?: true

    attribute :genders, Entries,
      constraints: [of: Flirtual.Data.Gender],
      allow_nil?: false,
      public?: true

    attribute :kinks, Entries,
      constraints: [of: Flirtual.Data.Kink],
      allow_nil?: false,
      public?: true
  end

  relationships do
    belongs_to :profile, Flirtual.Profiles.Profile do
      attribute_type Flirtual.AshLegacyShortUUID
      destination_attribute :user_id
      primary_key? true
      allow_nil? false
    end
  end
end
