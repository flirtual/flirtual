defmodule Flirtual.Profiles.Prompt do
  @moduledoc "A profile's answer to one of the `packages/data` prompts."
  use Ash.Resource,
    domain: Flirtual.Profiles,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  postgres do
    table "profile_prompts"
    repo Flirtual.Repo
    migration_types order: :integer

    references do
      reference :profile, on_delete: :delete
    end
  end

  actions do
    defaults [:read]
  end

  # Readable wherever its profile is.
  policies do
    policy action_type(:read) do
      authorize_if always()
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
