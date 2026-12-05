defmodule Flirtual.Chat.Conversation do
  @moduledoc """
  A conversation between two people. Its id is `Flirtual.Chat.conversation_id/2`, the one TalkJS
  gives it. Every change to it takes the next `seq` under its row lock, so messages order by
  `seq` and clients catch up by `version`. It only ever closes for both people at once.
  """
  use Ash.Resource,
    domain: Flirtual.Chat,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.AshLegacyShortUUID
  alias Flirtual.Chat.{Actions, Checks, Message, Participant}

  rest do
    load [:user_id, :participant_ids, :unread, :active_at]
    includes last_message: []
  end

  postgres do
    table "conversations"
    repo Flirtual.Repo

    migration_types id: :text, kind: :text, seq: :bigint

    references do
      reference :last_message, ignore?: true
    end
  end

  actions do
    defaults [:read]

    read :list do
      description "The actor's open conversations, the latest active first."
      filter expr(exists(participants, user_id == ^actor(:id) and is_nil(left_at)))
      prepare build(sort: [active_at: :desc, id: :desc])

      pagination offset?: true, default_limit: 10, max_page_size: 100, required?: false
    end

    action :open, :struct do
      description """
      Opens the conversation between two people, or reopens it, with a match message when it
      wasn't already open.
      """

      constraints instance_of: __MODULE__
      argument :user_ids, {:array, AshLegacyShortUUID}, allow_nil?: false
      argument :kind, :atom, allow_nil?: false, constraints: [one_of: [:love, :friend]]
      argument :id, :string
      argument :match_message, :boolean, allow_nil?: false, default: true

      run Actions.Open
    end

    action :disband do
      description "Closes a conversation for both people."
      argument :id, :string, allow_nil?: false
      run Actions.Disband
    end

    action :unmatch do
      description "Closes the conversation between two people, as an unmatch does."
      argument :user_id, AshLegacyShortUUID, allow_nil?: false
      argument :target_id, AshLegacyShortUUID, allow_nil?: false
      run Actions.Disband
    end

    action :leave do
      description "Leaves a conversation: unmatches, so it closes for both people."
      argument :id, :string, allow_nil?: false
      run Actions.Leave
    end

    action :observe do
      description """
      Succeeds when the actor, an admin, may read the conversation between two people while a
      report between them is unreviewed.
      """

      argument :user_id, AshLegacyShortUUID, allow_nil?: false
      argument :target_id, AshLegacyShortUUID, allow_nil?: false
      run Actions.Observe
    end

    action :socket_token, :map do
      description "A token for `/chat`, bound to the session that asked for it."

      constraints fields: [
                    token: [type: :string, allow_nil?: false],
                    expires_in: [type: :integer, allow_nil?: false]
                  ]

      run Actions.SocketToken
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if Checks.Reachable
    end

    policy action([:open, :disband, :unmatch]) do
      description "Only the API itself opens and closes conversations."
      forbid_if always()
    end

    policy action(:leave) do
      authorize_if {Checks.Participates, argument: :id}
    end

    policy action(:observe) do
      authorize_if {Flirtual.Checks.ActorHasTag, tag: :admin}
    end

    policy action(:socket_token) do
      authorize_if actor_present()
    end
  end

  attributes do
    attribute :id, :string, primary_key?: true, allow_nil?: false, public?: true

    attribute :kind, :atom,
      allow_nil?: false,
      public?: true,
      constraints: [one_of: [:love, :friend]]

    attribute :seq, :integer, allow_nil?: false, default: 0, public?: true

    create_timestamp :created_at, type: :utc_datetime_usec, public?: true
    update_timestamp :updated_at, type: :utc_datetime_usec
  end

  relationships do
    belongs_to :last_message, Message, attribute_type: AshLegacyShortUUID, public?: true
    has_many :participants, Participant
    has_many :messages, Message
  end

  calculations do
    calculate :role,
              :atom,
              expr(
                if exists(participants, user_id == ^actor(:id) and is_nil(left_at)) do
                  :participant
                else
                  :observer
                end
              ) do
      description "Whether the actor reads it as one of its people, or as an observing admin."
      constraints one_of: [:participant, :observer]
    end
  end

  aggregates do
    first :user_id, :participants, :user_id do
      description "The other person in it, for the actor."
      public? true
      filter expr(user_id != ^actor(:id))
    end

    list :participant_ids, :participants, :user_id do
      description "Who is still in it; someone else than the actor reads it only as an observer."
      public? true
      filter expr(is_nil(left_at))
    end

    exists :unread, :participants do
      description "Whether it has messages the actor hasn't read."
      public? true
      filter expr(user_id == ^actor(:id) and unread_count > 0)
    end

    first :active_at, :participants, :active_at do
      description "When it last changed, for the actor."
      public? true
      filter expr(user_id == ^actor(:id))
    end
  end
end
