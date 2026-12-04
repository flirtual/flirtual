defmodule Flirtual.Accounts.Preferences do
  @moduledoc "The account preferences profile visibility reads; not exposed on its own."
  use Ash.Resource, domain: Flirtual.Accounts, data_layer: AshPostgres.DataLayer

  postgres do
    table "preferences"
    repo Flirtual.Repo
    migrate? false
  end

  actions do
    defaults [:read]
  end

  attributes do
    attribute :user_id, Flirtual.Accounts.ShortUUID, primary_key?: true, allow_nil?: false
    attribute :nsfw, :boolean
  end
end
