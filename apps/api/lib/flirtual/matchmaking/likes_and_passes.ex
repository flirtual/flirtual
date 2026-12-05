defmodule Flirtual.Matchmaking.LikesAndPasses do
  @moduledoc "One profile's like or pass on another; not exposed on its own."
  use Ash.Resource, domain: Flirtual.Matchmaking, data_layer: AshPostgres.DataLayer

  postgres do
    table "likes_and_passes"
    repo Flirtual.Repo
    migrate? false
  end

  actions do
    defaults [:read]
  end

  attributes do
    attribute :profile_id, Flirtual.AshLegacyShortUUID, primary_key?: true, allow_nil?: false
    attribute :target_id, Flirtual.AshLegacyShortUUID, primary_key?: true, allow_nil?: false

    attribute :kind, :atom,
      primary_key?: true,
      allow_nil?: false,
      constraints: [one_of: [:love, :friend]]

    attribute :type, :atom, allow_nil?: false, constraints: [one_of: [:like, :pass]]
  end
end
