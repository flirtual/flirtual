defmodule Flirtual.Chat.ConversationSummary do
  @moduledoc """
  A conversation as the actor's matches list shows it, from whichever chat serves
  conversations (`Flirtual.Chat.enabled?/0`): the built-in one, through
  `Flirtual.Chat.Actions.Builtin`, or TalkJS, through `Flirtual.Chat.Actions.Talkjs`. Nothing
  is stored here, so a client reads and changes conversations the same way whichever chat
  holds them.
  """
  use Ash.Resource,
    domain: Flirtual.Chat,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.LegacyShortUUID
  alias Flirtual.Chat.Actions.Summaries
  alias Flirtual.Checks

  @message_fields [
    id: [type: :string, allow_nil?: false],
    sender_id: [type: :string],
    system: [type: :boolean, allow_nil?: false],
    kind: [type: :atom, constraints: [one_of: [:match]]],
    masked_text: [type: :string, allow_nil?: false],
    links: [
      type: {:array, :map},
      allow_nil?: false,
      constraints: [
        items: [
          fields: [
            start: [type: :integer, allow_nil?: false],
            length: [type: :integer, allow_nil?: false]
          ]
        ]
      ]
    ],
    created_at: [type: :utc_datetime_usec, allow_nil?: false]
  ]

  rest do
    type "conversation"
  end

  actions do
    action :list, :map do
      description """
      A page of the actor's conversations, latest message first, with whoever they're with
      still readable to them; `next` is the cursor for the page after it. A page can hold
      fewer than the others, or none, with a `next`.
      """

      constraints fields: [
                    results: [
                      type: {:array, :struct},
                      constraints: [items: [instance_of: __MODULE__]],
                      allow_nil?: false
                    ],
                    next: [type: :string]
                  ]

      argument :cursor, :string

      argument :started, :boolean,
        description: "Only those someone has written in, or only the matches no one has yet."

      run Summaries
    end

    action :get, :struct do
      description "One of the actor's conversations, with someone still readable to them."
      constraints instance_of: __MODULE__
      argument :conversation_id, :string, allow_nil?: false
      run Summaries
    end

    action :messages, :map do
      description """
      A page of a conversation's messages, oldest first: the latest, or those before `cursor`;
      `next` is the cursor for the page before it. Text is masked for the people in it, as
      the chat shows it, with the positions of its allowed links.
      """

      constraints fields: [
                    messages: [
                      type: {:array, :map},
                      allow_nil?: false,
                      constraints: [items: [fields: @message_fields]]
                    ],
                    next: [type: :string]
                  ]

      argument :conversation_id, :string, allow_nil?: false
      argument :cursor, :string

      run Summaries
    end

    action :mark_all_read do
      description "Marks the actor's conversations read: every one, or up to 100 on TalkJS."
      run Summaries
    end

    action :observe do
      description """
      Lets the actor, an admin, read the conversation between the two people of an unreviewed
      report: on TalkJS as an observer, for five minutes.
      """

      argument :report_id, LegacyShortUUID, allow_nil?: false

      run Summaries
    end
  end

  policies do
    policy action([:list, :get, :mark_all_read]) do
      description "a signed-in user whose account is active"
      authorize_if Checks.ActorActive
    end

    policy action(:messages) do
      forbid_unless Checks.ActorActive
      authorize_if {Flirtual.Chat.Checks.ReachesConversation, talkjs: true}
    end

    policy action(:observe) do
      authorize_if {Checks.ActorHasTag, tag: :admin}
    end
  end

  attributes do
    attribute :id, :string, primary_key?: true, allow_nil?: false, public?: true
    attribute :kind, Flirtual.Matchmaking.Kind, allow_nil?: false, public?: true

    attribute :user_id, LegacyShortUUID,
      public?: true,
      description: "Who the actor is talking to."

    attribute :participant_ids, {:array, LegacyShortUUID},
      allow_nil?: false,
      public?: true,
      description: "Who is talking, without anyone observing."

    attribute :unread, :boolean, allow_nil?: false, public?: true

    attribute :last_message, :map,
      public?: true,
      constraints: [
        fields: [
          id: [type: :string, allow_nil?: false],
          masked_text: [type: :string, allow_nil?: false],
          sender_id: [type: LegacyShortUUID],
          system: [type: :boolean, allow_nil?: false],
          kind: [type: :atom, constraints: [one_of: [:match]]],
          created_at: [type: :utc_datetime_usec, allow_nil?: false]
        ]
      ]

    attribute :created_at, :utc_datetime_usec, allow_nil?: false, public?: true
  end
end
