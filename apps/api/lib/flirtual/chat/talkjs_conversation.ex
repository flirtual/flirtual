defmodule Flirtual.Chat.TalkjsConversation do
  @moduledoc """
  A conversation held by TalkJS, while it is configured (`Flirtual.Chat.enabled?/0` is false),
  in the fields the built-in chat's `Flirtual.Chat.Conversation` answers with. Read from and
  changed on TalkJS by `Flirtual.Chat.Actions.Talkjs`; nothing is stored here. Every action
  is not found while the built-in chat is on.
  """
  use Ash.Resource,
    domain: Flirtual.Chat,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.AshLegacyShortUUID
  alias Flirtual.Chat.Actions.Talkjs
  alias Flirtual.Checks

  rest do
    type "talkjs_conversation"
  end

  actions do
    action :list, :map do
      description """
      A page of the actor's conversations, latest message first, with whoever they're with
      still readable to them; `next` is the cursor for the page after it.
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

      run fn input, context -> Talkjs.list(context.actor, input.arguments[:cursor]) end
    end

    action :get, :struct do
      description "One of the actor's conversations, with someone still readable to them."
      constraints instance_of: __MODULE__
      argument :id, :string, allow_nil?: false
      run fn input, context -> Talkjs.get(context.actor, input.arguments.id) end
    end

    action :leave do
      description """
      Takes the actor out of a conversation on TalkJS. Unmatching is the client's to do as
      well, with `forgetAnswers`.
      """

      argument :id, :string, allow_nil?: false
      run fn input, context -> Talkjs.leave(context.actor, input.arguments.id) end
    end

    action :mark_all_read do
      description "Marks up to 100 of the actor's unread conversations read."
      run fn _input, context -> Talkjs.mark_all_read(context.actor) end
    end

    action :observe do
      description """
      Adds the actor, an admin, to the conversation between two people as a read-only
      observer while `user_id`'s report of `target_id` is unreviewed, for five minutes.
      """

      argument :user_id, AshLegacyShortUUID, allow_nil?: false
      argument :target_id, AshLegacyShortUUID, allow_nil?: false

      run fn input, context ->
        Talkjs.observe(context.actor, input.arguments.user_id, input.arguments.target_id)
      end
    end
  end

  policies do
    policy action([:list, :get, :leave, :mark_all_read]) do
      description "a signed-in user whose account is active"
      authorize_if Checks.ActorActive
    end

    policy action(:observe) do
      authorize_if {Checks.ActorHasTag, tag: :admin}
    end
  end

  attributes do
    attribute :id, :string, primary_key?: true, allow_nil?: false, public?: true
    attribute :kind, Flirtual.Matchmaking.Kind, allow_nil?: false, public?: true

    attribute :user_id, AshLegacyShortUUID,
      public?: true,
      description: "Who the actor is talking to."

    attribute :participant_ids, {:array, AshLegacyShortUUID},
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
          sender_id: [type: AshLegacyShortUUID],
          system: [type: :boolean, allow_nil?: false],
          kind: [type: :atom, constraints: [one_of: [:match]]],
          created_at: [type: :utc_datetime_usec, allow_nil?: false]
        ]
      ]

    attribute :created_at, :utc_datetime_usec, allow_nil?: false, public?: true
  end
end
