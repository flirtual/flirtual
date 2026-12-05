defmodule Flirtual.Profiles.Prompt do
  @moduledoc "A profile's answer to one of the `packages/data` prompts."
  use Ash.Resource,
    domain: Flirtual.Profiles,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  # Not `prompt`, which names `Flirtual.Catalog.Prompt`, the question it answers.
  rest do
    type "profile_prompt"
  end

  postgres do
    table "profile_prompts"
    repo Flirtual.Repo
    migration_types order: :integer

    references do
      reference :profile, on_delete: :delete
    end
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      primary? true
      accept [:prompt, :response, :order]
    end

    update :update do
      primary? true
      accept [:response, :order]
    end
  end

  policies do
    policy action_type(:read) do
      description "wherever its profile is readable"
      authorize_if always()
    end

    policy action_type([:create, :update, :destroy]) do
      description "through its profile's `update_prompts`"
      authorize_if accessing_from(Flirtual.Profiles.Profile, :prompts)
    end
  end

  attributes do
    attribute :profile_id, Flirtual.AshLegacyShortUUID, primary_key?: true, allow_nil?: false

    attribute :prompt, Flirtual.Types.Entry,
      constraints: [of: Flirtual.Data.Prompt],
      source: :prompt_id,
      primary_key?: true,
      allow_nil?: false,
      public?: true

    attribute :response, :string, allow_nil?: false, public?: true
    attribute :order, :integer, allow_nil?: false
  end

  relationships do
    belongs_to :profile, Flirtual.Profiles.Profile do
      destination_attribute :user_id
      define_attribute? false
    end
  end

  identities do
    identity :profile_id_prompt_id, [:profile_id, :prompt]
  end
end
