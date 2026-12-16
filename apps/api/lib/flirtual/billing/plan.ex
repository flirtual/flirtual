defmodule Flirtual.Billing.Plan do
  @moduledoc """
  What a user can buy, from `packages/data`'s `plans.json`, with each store's product id. The
  file is the only storage: plans change when the API deploys.
  """
  use Ash.Resource,
    domain: Flirtual.Billing,
    data_layer: Ash.DataLayer.Simple,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  actions do
    read :read do
      primary? true
      manual Flirtual.Billing.Plan.Read
    end

    read :list do
      description "Every plan, named in the locale."
      argument :locale, :string, description: "The locale of `name`; English by default."
      manual Flirtual.Billing.Plan.Read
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
    attribute :product, :atom, constraints: [one_of: [:premium]], allow_nil?: false, public?: true
    attribute :purchasable, :boolean, allow_nil?: false, public?: true
    attribute :recurring, :boolean, allow_nil?: false, public?: true

    attribute :apple_id, :string,
      public?: true,
      description: "The App Store product id."

    attribute :google_id, :string,
      public?: true,
      description: "The Play Store product id, with its base plan after a colon."

    attribute :revenuecat_id, :string,
      public?: true,
      description: "The RevenueCat package that sells it in the apps."

    attribute :chargebee_id, :string, description: "The Chargebee item price that sells it."
  end

  @doc "The plan a store sells under `product_id`: a Chargebee item price, or an App Store or Play Store product."
  def by_store_product(:chargebee, product_id),
    do: Enum.find(Flirtual.Data.Plan.all(), &(&1.chargebee_id == product_id))

  def by_store_product(store, product_id) when store in [:app_store, :play_store],
    do: Enum.find(Flirtual.Data.Plan.all(), &(product_id in [&1.apple_id, &1.google_id]))
end
