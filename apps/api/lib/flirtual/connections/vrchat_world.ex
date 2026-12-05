defmodule Flirtual.Connections.VRChatWorld do
  @moduledoc "VRChat worlds, browsed by category through the account `Flirtual.VRChat` signs in as."
  use Ash.Resource,
    domain: Flirtual.Connections,
    data_layer: Ash.DataLayer.Simple,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  rest do
    type "vrchat_world"
  end

  @categories [:recommended, :spotlight, :active, :games, :new, :random]
  @per_page 10

  actions do
    read :read do
      primary? true
      manual __MODULE__.Read
    end

    read :by_category do
      description "A page of worlds in a category, as VRChat lists them."

      argument :category, :atom, allow_nil?: false, constraints: [one_of: @categories]

      argument :page, :integer,
        default: 0,
        constraints: [min: 0],
        description: "Which page of #{@per_page}, from 0."

      manual __MODULE__.Read
    end

    read :search do
      description "A page of worlds matching `query`, most relevant first."
      argument :query, :string, allow_nil?: false

      argument :page, :integer,
        default: 0,
        constraints: [min: 0],
        description: "Which page of #{@per_page}, from 0."

      manual __MODULE__.Read
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if Flirtual.Checks.SignedIn
    end
  end

  attributes do
    attribute :id, :string, primary_key?: true, allow_nil?: false, public?: true
    attribute :name, :string, allow_nil?: false, public?: true
    attribute :description, :string, allow_nil?: false, public?: true
    attribute :tags, {:array, :string}, allow_nil?: false, public?: true
    attribute :author_id, :string, allow_nil?: false, public?: true
    attribute :author_name, :string, allow_nil?: false, public?: true
    attribute :image_url, :string, allow_nil?: false, public?: true
    attribute :thumbnail_image_url, :string, allow_nil?: false, public?: true
  end

  @doc "How many worlds a page holds."
  def per_page, do: @per_page
end
