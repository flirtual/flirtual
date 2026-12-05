defmodule Flirtual.Catalog.Config.Info do
  @moduledoc "What `getConfig` answers with."
  use Ash.TypedStruct

  typed_struct do
    field :country, :string,
      description: "The request's country, as a lowercase ISO 3166 code; null when unknown."

    field :login_providers, {:array, :atom},
      allow_nil?: false,
      constraints: [items: [one_of: [:email, :phone, :apple, :discord, :google]]],
      description: "The login methods offered, in order."

    field :support, :boolean,
      allow_nil?: false,
      description: "Whether support tickets can be filed."

    field :knowledge_base, :boolean,
      allow_nil?: false,
      description: "Whether the knowledge base has articles to search."

    field :data_version, :string,
      allow_nil?: false,
      description: "The version of `packages/data` the server holds, to pass as `version`."
  end
end
