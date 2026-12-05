defmodule Flirtual.Media.Image do
  @moduledoc """
  A profile picture. Others only see it once processing gives it an `external_id`; locally,
  where nothing processes uploads, everyone sees every image and its original file.
  """
  use Ash.Resource,
    domain: Flirtual.Media,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.{AshLegacyShortUUID, Checks}

  @unprocessed_visible? Mix.env() == :dev

  postgres do
    table "profile_images"
    repo Flirtual.Repo

    migration_types order: :integer,
                    blur_hash: {:varchar, 255},
                    spatial_id: {:varchar, 255},
                    author_id: {:varchar, 255},
                    author_name: {:varchar, 255},
                    world_id: {:varchar, 255},
                    world_name: {:varchar, 255},
                    suspended_url: {:varchar, 255}

    references do
      reference :profile, on_delete: :delete, match_type: :full
    end

    custom_indexes do
      index [:profile_id, :order]
      index [:world_id]
    end
  end

  field_policies do
    field_policy [:external_id, :blur_hash, :spatial_id, :world_id, :world_name] do
      authorize_if always()
    end

    field_policy :original_file do
      description "the owner and moderators; everyone locally"
      authorize_if {Checks.SelfOrModerator, owner: :profile_id}
      if @unprocessed_visible?, do: authorize_if(always())
    end

    field_policy [:created_at, :updated_at] do
      description "the owner and moderators"
      authorize_if {Checks.SelfOrModerator, owner: :profile_id}
    end

    field_policy [:author_id, :author_name] do
      description "moderators"
      authorize_if {Checks.ActorHasTag, tag: :moderator}
    end
  end

  actions do
    defaults [:read]
  end

  policies do
    policy action_type(:read) do
      authorize_if {Checks.SelfOrModerator, owner: :profile_id}

      if @unprocessed_visible?,
        do: authorize_if(always()),
        else: authorize_if(expr(not is_nil(external_id)))
    end
  end

  attributes do
    attribute :id, AshLegacyShortUUID, primary_key?: true, allow_nil?: false, public?: true
    attribute :original_file, :string, allow_nil?: false, public?: true

    for field <- [
          :external_id,
          :blur_hash,
          :spatial_id,
          :author_id,
          :author_name,
          :world_id,
          :world_name
        ] do
      attribute field, :string, public?: true
    end

    attribute :blur_id, :string
    attribute :suspended_url, :string
    attribute :hash, :integer
    attribute :order, :integer
    attribute :created_at, :utc_datetime, allow_nil?: false, public?: true
    attribute :updated_at, :utc_datetime, allow_nil?: false, public?: true
  end

  relationships do
    belongs_to :profile, Flirtual.Profiles.Profile do
      attribute_type AshLegacyShortUUID
      destination_attribute :user_id
    end
  end

  identities do
    identity :original_file, [:original_file]
  end
end
