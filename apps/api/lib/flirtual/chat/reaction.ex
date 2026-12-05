defmodule Flirtual.Chat.Reaction do
  @moduledoc "One person's emoji on a message; changed through `Flirtual.Chat.Message`'s `react`."
  use Ash.Resource,
    domain: Flirtual.Chat,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  alias Flirtual.Accounts.User
  alias Flirtual.AshLegacyShortUUID
  alias Flirtual.Chat.{Checks, Message}

  postgres do
    table "message_reactions"
    repo Flirtual.Repo

    references do
      reference :message, on_delete: :delete
      reference :user, on_delete: :delete
    end

    custom_indexes do
      index [:user_id]
    end
  end

  actions do
    defaults [:read, :destroy, create: [:message_id, :user_id, :emoji]]
  end

  policies do
    policy action_type(:read) do
      authorize_if {Checks.Reachable, via: :message_conversation}
    end

    policy action_type([:create, :destroy]) do
      description "Only `Flirtual.Chat.Message`'s `react` changes reactions."
      forbid_if always()
    end
  end

  attributes do
    attribute :emoji, :string,
      primary_key?: true,
      allow_nil?: false,
      public?: true,
      constraints: [trim?: false]

    create_timestamp :created_at, type: :utc_datetime_usec
  end

  relationships do
    belongs_to :message, Message,
      attribute_type: AshLegacyShortUUID,
      primary_key?: true,
      allow_nil?: false

    belongs_to :user, User,
      attribute_type: AshLegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      public?: true
  end
end
