defmodule Flirtual.Profiles.AdvancedFilter do
  @moduledoc "One include or exclude filter on a profile's matches, readable by its owner."
  use Ash.Resource,
    domain: Flirtual.Profiles,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.Data.{Game, Gender, Interest, Kink, Platform, Sexuality}

  # Never shrinks, so existing filters still load.
  @categories [
    :gender,
    :sexuality,
    :relationships,
    :monopoly,
    :interest,
    :game,
    :platform,
    :personality,
    :domsub,
    :country,
    :language,
    :kink
  ]

  @entry_modules %{
    gender: Gender,
    sexuality: Sexuality,
    interest: Interest,
    game: Game,
    platform: Platform,
    kink: Kink
  }

  @doc "Every category, disabled ones included, so filters saved before a flag flipped load."
  def categories, do: @categories

  @doc "The categories new filters may use, given the feature flags."
  def enabled_categories do
    if(Flirtual.Features.advanced_filters?(), do: @categories, else: [])
    |> reject_disabled(Flirtual.Features.vr_tags?(), [:game, :platform])
    |> reject_disabled(Flirtual.Features.personality?(), [:personality])
  end

  defp reject_disabled(categories, true, _disabled), do: categories
  defp reject_disabled(categories, false, disabled), do: categories -- disabled

  @doc "The `Flirtual.Data` module a category's values are ids in, or nil for a fixed set."
  def entry_module(category), do: @entry_modules[category]

  @doc "How many filters a profile may have of each kind."
  def max_per_kind, do: 30

  postgres do
    table "profile_advanced_filters"
    repo Flirtual.Repo
    migration_types kind: :citext, category: :citext

    references do
      reference :profile, on_delete: :delete, match_type: :full, index?: true
    end
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      description "Run by its profile's `update_advanced_filters`, which authorizes it."
      accept [:profile_id, :kind, :category, :value]
      change Flirtual.Profiles.Changes.NormalizeFilterValue
      validate Flirtual.Profiles.Validations.AdvancedFilter
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if expr(profile_id == ^actor(:id))
    end

    policy action([:destroy, :create]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :profile_id, Flirtual.AshLegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      public?: true

    attribute :kind, :atom,
      constraints: [one_of: [:include, :exclude]],
      primary_key?: true,
      allow_nil?: false,
      public?: true

    attribute :category, :atom,
      constraints: [one_of: @categories],
      primary_key?: true,
      allow_nil?: false,
      public?: true

    attribute :value, :string, primary_key?: true, allow_nil?: false, public?: true
    create_timestamp :created_at, type: :utc_datetime
  end

  relationships do
    belongs_to :profile, Flirtual.Profiles.Profile do
      destination_attribute :user_id
      define_attribute? false
    end
  end
end
