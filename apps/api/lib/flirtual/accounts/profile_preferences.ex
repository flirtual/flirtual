defmodule Flirtual.Accounts.ProfilePreferences do
  @moduledoc "Who a profile is looking for, readable by its owner and by moderators."
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshGraphql.Resource, AshJsonApi.Resource, AshRest.Resource]

  alias Flirtual.Accounts.Entries

  graphql do
    type :profile_preferences
  end

  json_api do
    type "profile_preferences"
  end

  postgres do
    table "profile_preferences"
    repo Flirtual.Repo
    migrate? false
  end

  actions do
    defaults [:read]
  end

  policies do
    policy action_type(:read) do
      authorize_if {Flirtual.Accounts.Checks.SelfOrModerator, owner: :profile_id}
    end
  end

  attributes do
    attribute :profile_id, Flirtual.Accounts.ShortUUID, primary_key?: true, allow_nil?: false
    attribute :agemin, :integer, public?: true
    attribute :agemax, :integer, public?: true
    attribute :genders, Entries, constraints: [of: Flirtual.Data.Gender], public?: true
    attribute :kinks, Entries, constraints: [of: Flirtual.Data.Kink], public?: true
  end
end
