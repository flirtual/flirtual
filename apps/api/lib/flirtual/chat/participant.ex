defmodule Flirtual.Chat.Participant do
  @moduledoc """
  One person's place in a conversation: how far they have read (`last_read_seq`), how many
  messages they haven't (`unread_count`), the last change they were emailed about
  (`emailed_seq`), and when they left. Leaving is for both people at once.
  """
  use Ash.Resource,
    domain: Flirtual.Chat,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.Accounts.User
  alias Flirtual.LegacyShortUUID
  alias Flirtual.Chat.{Actions, Checks, Conversation}
  alias Flirtual.Matchmaking.Block

  postgres do
    table "conversation_participants"
    repo Flirtual.Repo

    migration_types conversation_id: :text,
                    last_read_seq: :bigint,
                    emailed_seq: :bigint

    references do
      reference :conversation, on_delete: :delete
      reference :user, on_delete: :delete
    end

    custom_indexes do
      index [:user_id]

      index ["user_id", "active_at DESC", "conversation_id DESC"],
        name: "conversation_participants_user_active_index",
        where: "left_at IS NULL"

      index [:user_id],
        name: "conversation_participants_user_unread_index",
        where: "left_at IS NULL AND unread_count > 0"
    end
  end

  actions do
    defaults [:read]

    read :unread do
      description """
      Someone's conversations with unread messages, the latest first, leaving out matches no
      one has written to yet, and those with someone no longer visible or blocked either way.
      """

      argument :user_id, LegacyShortUUID, allow_nil?: false

      filter expr(
               user_id == ^arg(:user_id) and is_nil(left_at) and unread_count > 0 and
                 conversation.started and
                 exists(
                   Flirtual.Chat.Participant,
                   conversation_id == parent(conversation_id) and user_id != parent(user_id) and
                     exists(user, status == :visible) and
                     not exists(
                       Block,
                       (profile_id == parent(parent(user_id)) and target_id == parent(user_id)) or
                         (target_id == parent(parent(user_id)) and profile_id == parent(user_id))
                     )
                 )
             )

      prepare build(sort: [active_at: :desc])
    end

    action :mark_read do
      description """
      Marks the actor's messages read up to `seq`, or all of them, counting what is still
      unread after it. While TalkJS serves conversations, marks all of them read there.
      """

      argument :conversation_id, :string, allow_nil?: false
      argument :seq, :integer
      run Actions.MarkRead
    end

    action :mark_conversations_read do
      description "Marks every conversation of the actor's read."
      run Actions.MarkRead
    end

    action :announce_visibility do
      description """
      Tells someone's matches that they stopped or started being visible, so their unread
      state follows.
      """

      argument :user_id, LegacyShortUUID, allow_nil?: false
      run Actions.AnnounceVisibility
    end

    action :delete_for_user, {:array, :map} do
      description """
      Deletes every conversation someone was in, before their account is deleted, and returns
      who else was in each: `%{conversation_id, user_id}`.
      """

      argument :user_id, LegacyShortUUID, allow_nil?: false
      run Actions.DeleteForUser
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if expr(user_id == ^actor(:id))
      authorize_if {Checks.Reachable, via: :conversation}
    end

    policy action(:unread) do
      description "Only someone themselves learns which of their conversations are unread."
      authorize_if expr(user_id == ^actor(:id))
    end

    policy action(:mark_read) do
      authorize_if {Checks.ReachesConversation, access: :write, talkjs: true}
    end

    policy action(:mark_conversations_read) do
      authorize_if actor_present()
    end

    policy action([:announce_visibility, :delete_for_user]) do
      description "Only the API itself runs these."
      forbid_if always()
    end
  end

  attributes do
    attribute :last_read_seq, :integer, allow_nil?: false, default: 0, public?: true
    attribute :unread_count, :integer, allow_nil?: false, default: 0, public?: true
    attribute :emailed_seq, :integer, allow_nil?: false, default: 0
    attribute :active_at, :utc_datetime_usec, allow_nil?: false, public?: true
    attribute :left_at, :utc_datetime_usec, public?: true

    create_timestamp :created_at, type: :utc_datetime_usec
  end

  relationships do
    belongs_to :conversation, Conversation,
      attribute_type: :string,
      primary_key?: true,
      allow_nil?: false,
      public?: true

    belongs_to :user, User,
      attribute_type: LegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      public?: true
  end
end
