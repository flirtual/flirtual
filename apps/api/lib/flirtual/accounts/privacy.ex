defmodule Flirtual.Accounts.Privacy do
  @moduledoc """
  Who may see each private part of a user's profile. Readable by them and by moderators; the
  profile's own field policies read it through `Flirtual.Accounts.Profile`'s calculations.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshGraphql.Resource, AshRest.Resource]

  graphql do
    type :privacy
  end

  postgres do
    table "preferences_privacy"
    repo Flirtual.Repo
    migrate? false
  end

  actions do
    defaults [:read]
  end

  policies do
    policy action_type(:read) do
      authorize_if {Flirtual.Accounts.Checks.SelfOrModerator, owner: :preferences_id}
    end
  end

  attributes do
    attribute :preferences_id, Flirtual.AshLegacyShortUUID, primary_key?: true, allow_nil?: false
    attribute :analytics, :boolean, allow_nil?: false, public?: true

    for field <- [:personality, :connections, :sexuality, :country, :kinks] do
      attribute field, :atom,
        constraints: [one_of: [:everyone, :matches, :me]],
        allow_nil?: false,
        public?: true
    end
  end
end
