defmodule Flirtual.Chat.Checks.Reachable do
  @moduledoc """
  Who may reach a conversation: the chat's one access rule, behind every read and write.

  - A person still in it (not left) may read and write while the other person is visible, or
    the reader is a moderator, and neither has blocked the other.
  - An admin who isn't in it may read it, never write, while a report between its two people
    is unreviewed.

  On conversations it filters them; with `via: :conversation` it filters what belongs to one,
  and with `via: :message_conversation` reactions, through their message.
  `access: :write` drops the admin's read-only access.
  """
  use Ash.Policy.FilterCheck

  alias Flirtual.Chat.Participant
  alias Flirtual.Matchmaking.Block
  alias Flirtual.Moderation.Report

  @impl true
  def describe(options), do: "the actor may #{options[:access] || :read} the conversation"

  @impl true
  def filter(%Flirtual.Accounts.User{} = actor, _authorizer, options) do
    conversation = conversation_filter(actor, options[:access] || :read)

    case options[:via] do
      nil -> conversation
      :conversation -> expr(exists(conversation, ^conversation))
      :message_conversation -> expr(exists(message.conversation, ^conversation))
    end
  end

  def filter(_, _, _), do: expr(false)

  @doc "The rule as a filter on conversations, for one actor and `:read` or `:write`."
  def conversation_filter(%Flirtual.Accounts.User{} = actor, access) do
    moderator? = :moderator in actor.tags

    in_it = expr(exists(participants, user_id == ^actor.id and is_nil(left_at)))

    participant =
      expr(
        ^in_it and
          exists(
            participants,
            user_id != ^actor.id and is_nil(left_at) and
              (^moderator? or exists(user, status == :visible)) and
              not exists(
                Block,
                (profile_id == ^actor.id and target_id == parent(user_id)) or
                  (target_id == ^actor.id and profile_id == parent(user_id))
              )
          )
      )

    if access == :read and :admin in actor.tags do
      # One of its people, still in it, filed an unreviewed report against the other.
      reported =
        expr(
          exists(
            participants,
            is_nil(left_at) and
              exists(
                Report,
                is_nil(reviewed_at) and user_id == parent(user_id) and
                  exists(
                    Participant,
                    conversation_id == parent(parent(conversation_id)) and
                      user_id == parent(target_id) and is_nil(left_at)
                  )
              )
          )
        )

      expr(^participant or (not (^in_it) and ^reported))
    else
      participant
    end
  end
end
