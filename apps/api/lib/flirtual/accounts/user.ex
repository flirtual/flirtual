defmodule Flirtual.Accounts.User do
  use Ash.Resource,
    domain: Flirtual.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshJsonApi.Resource]

  alias Flirtual.Accounts.{Block, Checks, Profile, ShortUUID}

  json_api do
    type "user"
    includes [:profile]
  end

  postgres do
    table "users"
    repo Flirtual.Repo
    # Ecto migrations own the table.
    migrate? false
  end

  actions do
    defaults [:read]
  end

  policies do
    policy action_type(:read) do
      forbid_if expr(not is_nil(^actor(:banned_at)))
      authorize_if expr(id == ^actor(:id))
      authorize_if {Checks.ActorHasTag, tag: :moderator}
      authorize_if expr(status == :visible and not exists(blocks, target_id == ^actor(:id)))
    end
  end

  attributes do
    attribute :id, ShortUUID do
      primary_key? true
      allow_nil? false
      public? true
    end

    attribute :status, :atom do
      constraints one_of: [:visible, :finished_profile, :onboarded, :registered]
      allow_nil? false
      public? true
    end
  end

  relationships do
    has_one :profile, Profile do
      destination_attribute :user_id
      public? true
    end

    has_many :blocks, Block do
      destination_attribute :profile_id
    end
  end
end
