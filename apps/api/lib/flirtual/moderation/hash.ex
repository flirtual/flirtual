defmodule Flirtual.Moderation.Hash do
  @moduledoc """
  A one-way hash of something that identifies an account (its email, a network or device it
  signed in from, a linked account, a name), so moderators hear when another account turns up
  with the same one (`check`). A banned account's hashes outlive it, linked to the post that
  announced its ban.

  Only the API records and reads these, never on someone's behalf, and nothing routes here.
  """
  use Ash.Resource,
    domain: Flirtual.Moderation,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  require Ash.Query

  alias Flirtual.AshLegacyShortUUID

  postgres do
    table "hashes"
    repo Flirtual.Repo
    migration_types type: :citext, hash: :varchar, suspended_url: :varchar

    identity_index_names user_type_hash: "hashes_user_id_type_hash_index"

    custom_indexes do
      index [:type, :hash]
      index [:user_id]
    end
  end

  actions do
    defaults [:read]

    create :record do
      description "Records that the account has the hash, once."
      accept [:user_id, :type, :hash]
      upsert? true
      upsert_identity :user_type_hash
      upsert_fields [:updated_at]
    end

    read :matching do
      description "Every account's record of a hash."
      argument :type, :ci_string, allow_nil?: false
      argument :hash, :string, allow_nil?: false
      filter expr(type == ^arg(:type) and hash == ^arg(:hash))
    end

    read :suspension do
      description "The post announcing the account's ban, from any of its hashes."
      get? true
      argument :user_id, AshLegacyShortUUID, allow_nil?: false
      filter expr(user_id == ^arg(:user_id) and not is_nil(suspended_url))
      prepare build(limit: 1)
    end

    action :check do
      description """
      Records that the account has `text` as its `type` (an email, an IP address, a username,
      …), and flags it to moderators when other accounts, or banned ones, have it too.
      """

      argument :user_id, AshLegacyShortUUID, allow_nil?: false
      argument :type, :string, allow_nil?: false
      argument :text, :string
      run Flirtual.Moderation.Hash.Check
    end

    action :suspend do
      description "Links the account's hashes to the post announcing its ban."
      argument :user_id, AshLegacyShortUUID, allow_nil?: false
      argument :suspended_url, :string, allow_nil?: false

      run fn input, _context ->
        %Ash.BulkResult{status: :success} =
          __MODULE__
          |> Ash.Query.filter(user_id == ^input.arguments.user_id)
          |> Ash.bulk_update!(
            :update_suspended_url,
            %{suspended_url: input.arguments.suspended_url},
            strategy: [:atomic],
            return_errors?: true
          )

        :ok
      end
    end

    action :forget do
      description "Forgets the account's hashes, so nothing recognises it again."
      argument :user_id, AshLegacyShortUUID, allow_nil?: false

      run fn input, _context ->
        %Ash.BulkResult{status: :success} =
          __MODULE__
          |> Ash.Query.filter(user_id == ^input.arguments.user_id)
          |> Ash.bulk_destroy!(:destroy, %{}, strategy: [:atomic], return_errors?: true)

        :ok
      end
    end

    update :update_suspended_url do
      accept [:suspended_url]
    end

    destroy :destroy
  end

  policies do
    policy always() do
      description "the API itself, never on someone's behalf"
      authorize_if actor_absent()
    end
  end

  attributes do
    attribute :id, AshLegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      default: &Flirtual.LegacyShortUUID.generate/0

    # No reference: a banned account's hashes outlive it.
    attribute :user_id, AshLegacyShortUUID
    attribute :type, :ci_string, allow_nil?: false
    attribute :hash, :string, allow_nil?: false
    attribute :suspended_url, :string

    update_timestamp :updated_at, type: :utc_datetime
  end

  identities do
    identity :user_type_hash, [:user_id, :type, :hash]
  end
end
