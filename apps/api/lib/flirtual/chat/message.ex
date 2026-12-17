defmodule Flirtual.Chat.Message do
  @moduledoc """
  A message in a conversation. Its text is stored as sent, encrypted, and masked when rendered
  (`Flirtual.Chat.Links`). Its `seq` orders it and `version` is the seq of its last change; a
  deleted message stays as an empty tombstone so clients can catch up by version.
  """
  use Ash.Resource,
    domain: Flirtual.Chat,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshCloak, AshRest.Resource]

  alias Flirtual.Accounts.User
  alias Flirtual.LegacyShortUUID
  alias Flirtual.Chat.{Actions, Checks, Conversation, Reaction}

  rest do
    load [:masked_text, :links]
  end

  postgres do
    table "messages"
    repo Flirtual.Repo

    migration_types conversation_id: :text, seq: :bigint, version: :bigint, kind: :text

    references do
      reference :conversation, on_delete: :delete
      reference :sender, on_delete: :nilify
      reference :reply_to, on_delete: :nilify
    end

    custom_indexes do
      index [:conversation_id, :seq], unique: true
      index [:conversation_id, :version]
      index [:reply_to_id], where: "reply_to_id IS NOT NULL"
      index [:sender_id]

      index [:conversation_id, :sender_id, :client_id],
        unique: true,
        where: "client_id IS NOT NULL"
    end
  end

  cloak do
    vault Flirtual.Vault.Messages
    attributes [:text]
    decrypt_by_default [:text]
  end

  actions do
    defaults [:read]

    create :insert do
      description "Stores a message the chat's own actions have already numbered."

      accept [
        :id,
        :conversation_id,
        :sender_id,
        :seq,
        :version,
        :system,
        :kind,
        :text,
        :reply_to_id,
        :gif_width,
        :gif_height,
        :client_id
      ]
    end

    update :revise do
      description "Records a change the chat's own actions have already numbered."
      accept [:text, :version, :gif_width, :gif_height, :edited_at, :deleted_at]
    end

    action :history, :map do
      description """
      A page of messages, oldest first: the latest, or those before `before` and from `from`
      on, with whether there are older ones.
      """

      argument :conversation_id, :string, allow_nil?: false
      argument :before, :integer
      argument :from, :integer
      argument :limit, :integer, constraints: [min: 1, max: 100]
      run Actions.History
    end

    action :changed_since, :map do
      description """
      Every message changed since `after_version`, by version, or `reset` when too much changed
      to catch up on.
      """

      argument :conversation_id, :string, allow_nil?: false
      argument :after_version, :integer, allow_nil?: false
      run Actions.Changes
    end

    action :send, :struct do
      description """
      Sends a message, or returns the one already sent with the same `client_id`. Notifies the
      other person by push and email unless they are viewing the conversation. While TalkJS
      serves conversations, posts the text there instead and answers with nothing.
      """

      constraints instance_of: __MODULE__
      allow_nil? true
      argument :conversation_id, :string, allow_nil?: false
      argument :text, :term
      argument :client_id, :term
      argument :reply_to_id, :term
      argument :gif, :term
      run Actions.Send
    end

    action :send_system, :struct do
      description "Posts a system message, unread for everyone in the conversation."
      constraints instance_of: __MODULE__
      argument :conversation_id, :string, allow_nil?: false
      argument :text, :string, allow_nil?: false
      argument :kind, :atom, constraints: [one_of: [:match]]
      run Actions.Send
    end

    action :edit, :struct do
      description "Changes the text of the actor's own message."
      constraints instance_of: __MODULE__
      argument :conversation_id, :string, allow_nil?: false
      argument :id, :string, allow_nil?: false
      argument :text, :term
      run Actions.Revise
    end

    action :delete, :struct do
      description "Deletes the actor's own message, leaving a tombstone."
      constraints instance_of: __MODULE__
      argument :conversation_id, :string, allow_nil?: false
      argument :id, :string, allow_nil?: false
      run Actions.Revise
    end

    action :react, :struct do
      description "Adds or removes the actor's reaction to a message."
      constraints instance_of: __MODULE__
      argument :conversation_id, :string, allow_nil?: false
      argument :id, :string, allow_nil?: false
      argument :emoji, :term
      argument :add, :boolean, allow_nil?: false, default: true
      run Actions.React
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if {Checks.Reachable, via: :conversation}
    end

    policy action([:history, :changed_since]) do
      authorize_if Checks.ReachesConversation
    end

    policy action(:send) do
      forbid_unless Flirtual.Checks.ActorActive
      forbid_unless Flirtual.Checks.ActorAcknowledged
      authorize_if {Checks.ReachesConversation, access: :write, talkjs: true}
    end

    policy action([:edit, :delete, :react]) do
      forbid_unless Flirtual.Checks.ActorActive
      forbid_unless Flirtual.Checks.ActorAcknowledged
      authorize_if {Checks.ReachesConversation, access: :write}
    end

    policy action([:insert, :revise, :send_system]) do
      description "Only the chat's own actions run these."
      forbid_if always()
    end
  end

  attributes do
    uuid_primary_key :id, type: LegacyShortUUID, public?: true, writable?: true

    attribute :seq, :integer, allow_nil?: false, public?: true
    attribute :version, :integer, allow_nil?: false, public?: true
    attribute :system, :boolean, allow_nil?: false, default: false, public?: true
    attribute :kind, :atom, public?: true, constraints: [one_of: [:match]]

    attribute :text, :string,
      allow_nil?: false,
      constraints: [trim?: false, allow_empty?: true]

    attribute :gif_width, :integer, public?: true
    attribute :gif_height, :integer, public?: true
    attribute :client_id, :uuid, public?: true
    attribute :edited_at, :utc_datetime_usec, public?: true
    attribute :deleted_at, :utc_datetime_usec, public?: true

    create_timestamp :created_at, type: :utc_datetime_usec, public?: true
  end

  relationships do
    belongs_to :conversation, Conversation,
      attribute_type: :string,
      allow_nil?: false,
      public?: true

    belongs_to :sender, User, attribute_type: LegacyShortUUID, public?: true
    belongs_to :reply_to, __MODULE__, attribute_type: LegacyShortUUID, public?: true

    has_many :reactions, Reaction do
      sort created_at: :asc
    end
  end

  calculations do
    calculate :masked_text, :string, {__MODULE__.Rendered, part: :text} do
      description "The text as shown, with links the chat doesn't allow masked."
      public? true
    end

    calculate :links, {:array, :map}, {__MODULE__.Rendered, part: :links} do
      description "Where the allowed links are in `masked_text`, in UTF-16 positions."
      public? true
    end
  end
end
