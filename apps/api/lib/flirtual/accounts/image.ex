defmodule Flirtual.Accounts.Image do
  @moduledoc """
  A profile picture. Others only see it once processing gives it an `external_id`; locally,
  where nothing processes uploads, everyone sees every image and its original file.
  """
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshGraphql.Resource, AshJsonApi.Resource, AshRest.Resource]

  alias Flirtual.Accounts.Checks
  alias Flirtual.AshLegacyShortUUID

  @unprocessed_visible? Mix.env() == :dev

  graphql do
    type :image
  end

  json_api do
    type "image"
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

  postgres do
    table "profile_images"
    repo Flirtual.Repo
    migrate? false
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
    attribute :profile_id, AshLegacyShortUUID, allow_nil?: false
    attribute :original_file, :string, public?: true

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

    attribute :order, :integer
    attribute :created_at, :utc_datetime, allow_nil?: false, public?: true
    attribute :updated_at, :utc_datetime, allow_nil?: false, public?: true
  end
end
