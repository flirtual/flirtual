defmodule Flirtual.Matchmaking.Block do
  @moduledoc "One profile blocking another; not exposed on its own."
  use Ash.Resource, domain: Flirtual.Matchmaking, data_layer: AshPostgres.DataLayer

  alias Flirtual.Accounts.User
  alias Flirtual.AshLegacyShortUUID

  postgres do
    table "blocks"
    repo Flirtual.Repo

    references do
      reference :profile, on_delete: :delete, match_type: :full, index?: true
      reference :target, on_delete: :delete, match_type: :full, index?: true
    end
  end

  actions do
    defaults [:read]
  end

  attributes do
    attribute :id, AshLegacyShortUUID, primary_key?: true, allow_nil?: false
    attribute :created_at, :utc_datetime, allow_nil?: false
  end

  relationships do
    belongs_to :profile, User, attribute_type: AshLegacyShortUUID, allow_nil?: false
    belongs_to :target, User, attribute_type: AshLegacyShortUUID, allow_nil?: false
  end

  identities do
    identity :profile_id_target_id, [:profile_id, :target_id]
  end
end
