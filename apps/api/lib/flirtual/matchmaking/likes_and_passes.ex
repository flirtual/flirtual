defmodule Flirtual.Matchmaking.LikesAndPasses do
  @moduledoc "One profile's like or pass on another; not exposed on its own."
  use Ash.Resource, domain: Flirtual.Matchmaking, data_layer: AshPostgres.DataLayer

  alias Flirtual.AshLegacyShortUUID
  alias Flirtual.Profiles.Profile

  postgres do
    table "likes_and_passes"
    repo Flirtual.Repo
    migration_types kind: :citext, type: :citext, source: :citext
    migration_defaults source: ~S("unknown")

    references do
      reference :profile, on_delete: :delete, match_type: :full, index?: true
      reference :target, on_delete: :delete, match_type: :full, index?: true
    end

    custom_indexes do
      index [:created_at]
      index [:profile_id, :created_at]
      index [:profile_id, :type, :kind]
      index [:target_id, :type]
    end
  end

  actions do
    defaults [:read]
  end

  attributes do
    attribute :profile_id, AshLegacyShortUUID, primary_key?: true, allow_nil?: false
    attribute :target_id, AshLegacyShortUUID, primary_key?: true, allow_nil?: false

    attribute :kind, :atom,
      primary_key?: true,
      allow_nil?: false,
      constraints: [one_of: [:love, :friend]]

    attribute :type, :atom, allow_nil?: false, constraints: [one_of: [:like, :pass]]

    attribute :source, :atom,
      allow_nil?: false,
      default: :unknown,
      constraints: [one_of: [:love, :friend, :direct, :likes, :unknown]]

    attribute :created_at, :utc_datetime, allow_nil?: false
  end

  relationships do
    belongs_to :profile, Profile, destination_attribute: :user_id, define_attribute?: false
    belongs_to :target, Profile, destination_attribute: :user_id, define_attribute?: false
  end
end
