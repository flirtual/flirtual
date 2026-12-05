defmodule Flirtual.Matchmaking.Block do
  @moduledoc "One profile blocking another; not exposed on its own."
  use Ash.Resource, domain: Flirtual.Matchmaking, data_layer: AshPostgres.DataLayer

  postgres do
    table "blocks"
    repo Flirtual.Repo
    migrate? false
  end

  actions do
    defaults [:read]
  end

  attributes do
    attribute :id, Flirtual.AshLegacyShortUUID, primary_key?: true, allow_nil?: false
    attribute :profile_id, Flirtual.AshLegacyShortUUID, allow_nil?: false
    attribute :target_id, Flirtual.AshLegacyShortUUID, allow_nil?: false
  end
end
