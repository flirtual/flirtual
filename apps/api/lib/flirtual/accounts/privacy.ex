defmodule Flirtual.Accounts.Privacy do
  @moduledoc "Who may see each private part of a profile; not exposed on its own."
  use Ash.Resource, domain: Flirtual.Accounts, data_layer: AshPostgres.DataLayer

  postgres do
    table "preferences_privacy"
    repo Flirtual.Repo
    migrate? false
  end

  actions do
    defaults [:read]
  end

  attributes do
    attribute :preferences_id, Flirtual.Accounts.ShortUUID, primary_key?: true, allow_nil?: false

    for field <- [:personality, :sexuality, :country, :kinks] do
      attribute field, :atom, constraints: [one_of: [:everyone, :matches, :me]]
    end
  end
end
