defmodule Flirtual.Accounts.Privacy do
  @moduledoc """
  Who may see each private part of a user's profile. Readable by them and by moderators; the
  profile's own field policies read it through `Flirtual.Profiles.Profile`'s calculations.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  postgres do
    table "preferences_privacy"
    repo Flirtual.Repo

    migration_defaults analytics: "true",
                       personality: ~S("everyone"),
                       connections: ~S("everyone"),
                       sexuality: ~S("everyone"),
                       country: ~S("everyone"),
                       kinks: ~S("everyone")

    references do
      reference :preferences, on_delete: :delete, match_type: :full
    end
  end

  actions do
    defaults [:read]

    update :update do
      accept [:analytics, :personality, :connections, :sexuality, :country, :kinks]
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if {Flirtual.Checks.SelfOrModerator, owner: :preferences_id}
    end

    policy action_type(:update) do
      forbid_if expr(not is_nil(^actor(:banned_at)))
      authorize_if expr(preferences_id == ^actor(:id))
    end
  end

  attributes do
    attribute :analytics, :boolean, allow_nil?: false, public?: true

    for field <- [:personality, :connections, :sexuality, :country, :kinks] do
      attribute field, :atom,
        constraints: [one_of: [:everyone, :matches, :me]],
        allow_nil?: false,
        public?: true
    end
  end

  relationships do
    belongs_to :preferences, Flirtual.Accounts.Preferences do
      attribute_type Flirtual.AshLegacyShortUUID
      destination_attribute :user_id
      attribute_public? true
      primary_key? true
      allow_nil? false
    end
  end
end
