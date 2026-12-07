defmodule Flirtual.Matchmaking.LikesAndPasses do
  @moduledoc """
  One person's answer to another in a mode: a like or a pass. Two likes either way make a match.
  `source` records where the answer was given; a pass from Discover can still be turned into a
  like from the likes list.
  """
  use Ash.Resource,
    domain: Flirtual.Matchmaking,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.AshLegacyShortUUID
  alias Flirtual.Checks
  alias Flirtual.Matchmaking.{Block, LikesAndPasses}
  alias Flirtual.Preparations.EmitAfter
  alias Flirtual.Profiles.Profile

  rest do
    load [:passed]
  end

  postgres do
    table "likes_and_passes"
    repo Flirtual.Repo
    migration_types kind: :citext, type: :citext, source: :citext
    migration_defaults source: ~S("unknown"), created_at: "nil"

    references do
      reference :profile, on_delete: :delete, match_type: :full, index?: true
      reference :target, on_delete: :delete, match_type: :full, index?: true
    end

    custom_indexes do
      index [:created_at]
      index [:profile_id, :created_at]
      index [:profile_id, :type, :kind]
      index [:target_id, :type]
    end
  end

  actions do
    defaults [:read, :destroy]

    create :create do
      accept [:profile_id, :target_id, :type, :kind, :source]
    end

    update :answer_from_likes do
      description "Turns a pass from Discover into an answer from the likes list."
      accept [:type]
      change set_attribute(:source, :likes)
      change set_attribute(:created_at, &DateTime.utc_now/0)
    end

    read :received do
      description """
      People who liked the actor and are waiting on an answer, those the actor hasn't passed on
      first, newest first.
      """

      argument :kind, Flirtual.Matchmaking.Kind

      argument :gender, :atom,
        constraints: [one_of: [:man, :woman, :other]],
        description: "Only people of this gender, or of one counted under it."

      pagination offset?: true, required?: false, default_limit: 20, max_page_size: 100
      prepare LikesAndPasses.Received
    end

    action :respond, LikesAndPasses.Response do
      description "Likes or passes on someone, from Discover, a profile or the likes list."
      argument :target_id, AshLegacyShortUUID, allow_nil?: false
      argument :type, :atom, allow_nil?: false, constraints: [one_of: [:like, :pass]]
      argument :kind, Flirtual.Matchmaking.Kind, allow_nil?: false

      argument :source, :atom,
        default: :unknown,
        constraints: [one_of: [:love, :friend, :direct, :likes, :unknown]]

      emit Flirtual.Matchmaking.Signals, :users_matched,
        dynamic?: true,
        description: "When the like makes a match."

      prepare {EmitAfter,
               signals: Flirtual.Matchmaking.Signals,
               signal: :users_matched,
               payload: {LikesAndPasses.Respond, :users_matched}}

      run LikesAndPasses.Respond
    end

    action :undo, LikesAndPasses.Undone do
      description "Takes back the actor's last answer in a mode, putting that person back first."
      argument :kind, Flirtual.Matchmaking.Kind, allow_nil?: false

      emit Flirtual.Matchmaking.Signals, :users_unmatched,
        dynamic?: true,
        description: "When the like taken back made a match."

      prepare {EmitAfter,
               signals: Flirtual.Matchmaking.Signals,
               signal: :users_unmatched,
               payload: {LikesAndPasses.Undo, :users_unmatched}}

      run LikesAndPasses.Undo
    end

    action :unmatch do
      description "Takes back the actor's answers to someone, ending a match."
      argument :target_id, AshLegacyShortUUID, allow_nil?: false

      emit Flirtual.Matchmaking.Signals, :users_unmatched,
        dynamic?: true,
        description: "Always; its listener checks they haven't matched again since."

      prepare {EmitAfter,
               signals: Flirtual.Matchmaking.Signals,
               signal: :users_unmatched,
               payload: {LikesAndPasses.Unmatch, :users_unmatched}}

      run LikesAndPasses.Unmatch
    end

    action :preview, LikesAndPasses.Preview do
      description "How many people are waiting on an answer from the actor, with a few avatars."
      run LikesAndPasses.Summarize
    end

    action :reset_likes, :integer do
      description "Forgets the actor's likes nobody returned, so those people come up again."
      run {LikesAndPasses.Reset, type: :like}
    end

    action :reset_passes, :integer do
      description "Forgets the actor's passes, so those people come up again."
      run {LikesAndPasses.Reset, type: :pass}
    end

    action :notify_match do
      argument :signal, :struct,
        allow_nil?: false,
        constraints: [instance_of: Flirtual.Matchmaking.Signals.UsersMatched]

      run LikesAndPasses.NotifyMatch
    end

    action :close_conversation do
      argument :signal, :struct,
        allow_nil?: false,
        constraints: [instance_of: Flirtual.Matchmaking.Signals.UsersUnmatched]

      run LikesAndPasses.CloseConversation
    end
  end

  policies do
    # Its own jobs: the compute trigger and signal listeners.
    bypass AshOban.Checks.AshObanInteraction do
      authorize_if always()
    end

    # Answers either way between the actor and someone else, as `exists` reads them.
    policy action(:read) do
      authorize_if expr(profile_id == ^actor(:id) or target_id == ^actor(:id))
    end

    policy action([:received, :unmatch, :preview, :reset_likes, :reset_passes]) do
      authorize_if Checks.ActorActive
    end

    policy action(:received) do
      authorize_if Checks.ActorPremium
    end

    policy action([:respond, :undo]) do
      forbid_unless Checks.ActorActive
      authorize_if Checks.ActorAcknowledged
    end

    policy action([:destroy, :create, :answer_from_likes, :notify_match, :close_conversation]) do
      description "the system only: background jobs, or code that skips authorization"
      authorize_if AshOban.Checks.AshObanInteraction
    end
  end

  attributes do
    attribute :profile_id, AshLegacyShortUUID,
      primary_key?: true,
      allow_nil?: false,
      public?: true

    attribute :target_id, AshLegacyShortUUID, primary_key?: true, allow_nil?: false

    attribute :kind, Flirtual.Matchmaking.Kind,
      primary_key?: true,
      allow_nil?: false,
      public?: true

    attribute :type, :atom, allow_nil?: false, constraints: [one_of: [:like, :pass]]

    attribute :source, :atom,
      allow_nil?: false,
      default: :unknown,
      constraints: [one_of: [:love, :friend, :direct, :likes, :unknown]]

    attribute :created_at, :utc_datetime,
      allow_nil?: false,
      public?: true,
      default: &DateTime.utc_now/0
  end

  relationships do
    belongs_to :profile, Profile, destination_attribute: :user_id, define_attribute?: false
    belongs_to :target, Profile, destination_attribute: :user_id, define_attribute?: false
  end

  signals_in do
    from Flirtual.Matchmaking.Signals do
      on :users_matched, :notify_match, delivery: {AshOban.Signals, queue: :notifications}
      on :users_unmatched, :close_conversation, delivery: {AshOban.Signals, queue: :notifications}
    end
  end

  calculations do
    calculate :passed,
              :boolean,
              expr(
                exists(
                  LikesAndPasses,
                  profile_id == parent(target_id) and target_id == parent(profile_id)
                )
              ),
              public?: true,
              description: "Whether the actor passed on them in Discover before they liked."

    calculate :blocked,
              :boolean,
              expr(
                exists(
                  Block,
                  (profile_id == parent(profile_id) and target_id == parent(target_id)) or
                    (profile_id == parent(target_id) and target_id == parent(profile_id))
                )
              )
  end
end
