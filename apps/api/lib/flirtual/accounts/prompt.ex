defmodule Flirtual.Accounts.Prompt do
  @moduledoc "A profile's answer to one of the `packages/data` prompts."
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshGraphql.Resource, AshJsonApi.Resource, AshRest.Resource]

  graphql do
    type :prompt
  end

  json_api do
    type "prompt"

    primary_key do
      keys [:profile_id, :prompt]
      delimiter "~"
    end
  end

  postgres do
    table "profile_prompts"
    repo Flirtual.Repo
    migrate? false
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
    attribute :profile_id, Flirtual.Accounts.ShortUUID, primary_key?: true, allow_nil?: false

    attribute :prompt, Flirtual.Accounts.Entry,
      constraints: [of: Flirtual.Data.Prompt],
      source: :prompt_id,
      primary_key?: true,
      allow_nil?: false,
      public?: true

    attribute :response, :string, allow_nil?: false, public?: true
    attribute :order, :integer
  end
end
