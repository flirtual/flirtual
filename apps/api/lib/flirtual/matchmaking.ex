defmodule Flirtual.Matchmaking do
  @moduledoc """
  Who sees whom: blocks, likes and passes, and each person's queue in each mode, refilled from
  `Flirtual.Search`. Free accounts get a number of likes and browses a day, reset at 9:00 UTC;
  accounts still in trial get a smaller allowance, once.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain, Ash.Policy.Authorizer]

  require Ash.Query

  alias Flirtual.Billing.Entitlement
  alias Flirtual.Matchmaking.{Block, LikesAndPasses, Prospect, Queue}
  alias Flirtual.Accounts

  rest do
    routes do
      base_route "/matchmaking/queues/:kind", Queue do
        get :current, route: "/", operation_id: "getQueue"
        delete :dismiss_notice, route: "/notice", operation_id: "dismissQueueNotice"
      end

      base_route "/matchmaking/queues/:kind/responses", LikesAndPasses do
        post :respond, operation_id: "respondToProspect"
        delete :undo, route: "/last", operation_id: "undoResponse"
      end

      base_route "/matchmaking/prospects", Prospect do
        delete :skip, route: "/:user_id", operation_id: "skipProspect"
      end

      base_route "/relationships", LikesAndPasses do
        index :received, route: "/likes", operation_id: "listLikes"
        get :preview, route: "/likes/summary", operation_id: "getLikesSummary"
        delete :reset_likes, route: "/likes", operation_id: "resetLikes"
        delete :reset_passes, route: "/passes", operation_id: "resetPasses"
        delete :unmatch, route: "/:user_id/match", operation_id: "unmatchUser"
      end

      base_route "/relationships/:user_id/block", Block do
        post :create, route: "/", operation_id: "blockUser"
        delete :unblock, route: "/", operation_id: "unblockUser"
      end
    end
  end

  resources do
    resource Block do
      define :block, action: :create, args: [:user_id]
      define :block_reported, action: :create_from_report, args: [:user_id]
      define :unblock, action: :unblock, args: [:user_id]
    end

    resource LikesAndPasses do
      define :respond, action: :respond, args: [:target_id, :type, :kind]
      define :undo, action: :undo, args: [:kind]
      define :unmatch, action: :unmatch, args: [:user_id]
    end

    resource Prospect

    resource Queue do
      define :get_queue, action: :current, args: [:kind]
    end
  end

  policies do
    policy always() do
      authorize_if Flirtual.Checks.ActorNotBanned
    end
  end

  # Free users, per mode, per day.
  @daily_likes_limit 15
  @daily_browses_limit 30

  # Users with an incomplete profile or unconfirmed email.
  @trial_likes_limit 7
  @trial_browses_limit 15

  # Never shrinks, so rows of a disabled kind still load.
  @kinds [:love, :friend]

  @doc "The modes with queues, without Homie Mode when it's off."
  def kinds, do: if(Flirtual.Features.homie_mode?(), do: @kinds, else: @kinds -- [:friend])

  @doc "Every mode, disabled ones included, for cleanup that must reach their rows."
  def all_kinds, do: @kinds

  def kind?(kind) when is_atom(kind), do: kind in kinds()

  @doc "A match between a Date Mode like and a Homie Mode like is a Homie Mode match."
  def reduce_kind(a, b) when a === :friend or b === :friend, do: enabled_kind(:friend)
  def reduce_kind(_, _), do: :love

  @doc "A Homie Mode like counts as a Date Mode like while Homie Mode is off."
  def enabled_kind(:friend), do: if(Flirtual.Features.homie_mode?(), do: :friend, else: :love)
  def enabled_kind(kind), do: kind

  @doc "When today's likes and browses reset: the next 9:00 UTC."
  def next_reset_at do
    now = DateTime.utc_now()
    today = DateTime.new!(Date.utc_today(), ~T[09:00:00])

    case DateTime.compare(now, today) do
      :lt -> today
      _ -> DateTime.add(today, 24 * 60 * 60)
    end
  end

  def last_reset_at, do: DateTime.add(next_reset_at(), -24 * 60 * 60)

  @doc "A person's queue in a mode, as stored, or a fresh one."
  def queue(user_id, kind) do
    Queue
    |> Ash.Query.filter(profile_id == ^user_id and kind == ^kind)
    |> Ash.read_one!(authorize?: false) ||
      %Queue{
        profile_id: user_id,
        kind: kind,
        fallback_active: false,
        undone: false,
        likes_count: 0,
        passes_count: 0
      }
  end

  @doc "A person's queue in a mode, with a row, its daily counts zeroed once they're stale."
  def open_queue!(user_id, kind) do
    queue =
      Queue
      |> Ash.Changeset.for_create(:open, %{profile_id: user_id, kind: kind})
      |> Ash.create!(authorize?: false)

    if stale?(queue),
      do:
        Ash.update!(queue, %{likes_count: 0, passes_count: 0, reset_at: next_reset_at()},
          action: :set,
          authorize?: false
        ),
      else: queue
  end

  def stale?(%Queue{reset_at: nil}), do: true
  def stale?(%Queue{reset_at: reset_at}), do: DateTime.before?(reset_at, DateTime.utc_now())

  def trial?(%Flirtual.Accounts.User{} = user),
    do:
      user.status in [:registered, :onboarded] or
        (is_nil(user.email_confirmed_at) and is_nil(user.phone_confirmed_at))

  def trial_exhausted?(%Flirtual.Accounts.User{} = user),
    do:
      user.likes_count + user.passes_count >= @trial_browses_limit or
        user.likes_count >= @trial_likes_limit

  @doc "What someone in trial must do to keep browsing."
  def trial_error(%Flirtual.Accounts.User{status: :finished_profile}), do: :confirm_email
  def trial_error(_), do: :finish_profile

  @doc "How many likes and browses someone has used and may use, or nil without limits."
  def limits(%Flirtual.Accounts.User{} = user, %Queue{} = queue) do
    cond do
      Entitlement.premium?(user.entitlements) ->
        nil

      trial?(user) ->
        %{
          likes: %{used: user.likes_count, max: @trial_likes_limit},
          browses: %{used: user.likes_count + user.passes_count, max: @trial_browses_limit},
          reset_at: nil
        }

      true ->
        {likes, passes} =
          if stale?(queue), do: {0, 0}, else: {queue.likes_count, queue.passes_count}

        %{
          likes: %{used: likes, max: @daily_likes_limit},
          browses: %{used: likes + passes, max: @daily_browses_limit},
          reset_at: next_reset_at()
        }
    end
  end

  @doc "Why someone may not answer one more person, if they may not."
  def limit_reached(%Flirtual.Accounts.User{} = user, %Queue{} = queue, type) do
    case limits(user, queue) do
      nil ->
        nil

      %{reset_at: nil} ->
        if trial_exhausted?(user) or (type == :like and user.likes_count >= @trial_likes_limit),
          do: trial_error(user)

      %{likes: likes, browses: browses} ->
        cond do
          browses.used >= browses.max -> :out_of_browses
          type == :like and likes.used >= likes.max -> :out_of_likes
          true -> nil
        end
    end
  end

  @doc "Recomputes a person's queue in a job; a recompute already waiting covers it."
  def enqueue_compute(user_id, kind) do
    user_id |> open_queue!(kind) |> AshOban.run_trigger(:compute)
    :ok
  end

  @doc """
  After a change to someone's matchmaking settings, prunes each queue to its current profile and
  undo anchor, so free users can't farm profiles by changing them, then recomputes.
  """
  def refresh_queues(user_id, opts \\ []) do
    # Before pruning, so a recompute still searching with the old filters can't write after it.
    if Keyword.get(opts, :filters_updated, false) do
      now = DateTime.utc_now()

      for kind <- @kinds,
          do:
            user_id
            |> open_queue!(kind)
            |> Ash.update!(%{filters_updated_at: now}, action: :set, authorize?: false)
    end

    for kind <- @kinds do
      protected =
        Enum.reject(
          [
            uncompleted(user_id, kind) |> List.first(),
            last_completed(user_id, kind)
          ],
          &is_nil/1
        )

      Prospect
      |> Ash.Query.filter(
        profile_id == ^user_id and kind == ^kind and id not in ^Enum.map(protected, & &1.id)
      )
      |> Ash.bulk_destroy!(:destroy, %{}, strategy: :atomic, authorize?: false)
    end

    Enum.each(kinds(), &enqueue_compute(user_id, &1))
  end

  @doc "Forgets someone's likes and passes on another, ending any match between them."
  def forget_answers(profile_id, target_id) do
    LikesAndPasses
    |> Ash.Query.filter(profile_id == ^profile_id and target_id == ^target_id)
    |> Ash.bulk_destroy!(:destroy, %{}, strategy: :atomic, authorize?: false)

    :ok
  end

  def uncompleted(user_id, kind, limit \\ nil) do
    Prospect
    |> Ash.Query.for_read(:uncompleted, %{profile_id: user_id, kind: kind})
    |> then(&if(limit, do: Ash.Query.limit(&1, limit), else: &1))
    |> Ash.read!(authorize?: false)
  end

  def last_completed(user_id, kind) do
    Prospect
    |> Ash.Query.for_read(:last_completed, %{profile_id: user_id, kind: kind})
    |> Ash.read_one!(authorize?: false)
  end

  @doc "The position just ahead of everyone in a queue."
  def head_position(user_id, kind) do
    case Prospect
         |> Ash.Query.filter(profile_id == ^user_id and kind == ^kind)
         |> Ash.min!(:position, authorize?: false) do
      nil -> 0
      position -> position
    end
  end

  # Selectivity weight for a user's likes, from their like/pass ratio over
  # their last 150 actions: 1x at 1:1, up to 1.5x at 1:9, down to 0.5x at 9:1.
  @pickiness_window 150

  def like_multiplier(user_id) do
    recent =
      LikesAndPasses
      |> Ash.Query.filter(profile_id == ^user_id)
      |> Ash.Query.sort(created_at: :desc)
      |> Ash.Query.limit(@pickiness_window)
      |> Ash.Query.select([:type])
      |> Ash.read!(authorize?: false)

    likes = Enum.count(recent, &(&1.type == :like))
    like_multiplier(likes, length(recent) - likes)
  end

  def like_multiplier(0, 0), do: 1.0

  def like_multiplier(likes, passes) do
    fraction = likes / (likes + passes)

    (1.0 + (0.5 - fraction) * 1.25)
    |> min(1.5)
    |> max(0.5)
  end

  @doc "Opens the conversation two matched people talk in."
  def create_match_conversation(user_a, user_b, kind) do
    if Flirtual.Chat.enabled?(),
      do: Flirtual.Chat.open_conversation([user_a.id, user_b.id], kind),
      else: create_talkjs_conversation(user_a, user_b, kind)
  end

  defp create_talkjs_conversation(user_a, user_b, kind) do
    alias Flirtual.{Conversation, LegacyShortUUID, Talkjs}

    conversation_id = Talkjs.new_conversation_id(user_a, user_b)

    with {:ok, conversation} <-
           Talkjs.update_conversation(conversation_id, %{
             participants: [
               LegacyShortUUID.decode!(user_a.id),
               LegacyShortUUID.decode!(user_b.id)
             ],
             subject: Conversation.encode(:kind, kind)
           }),
         {:ok, _} <-
           Talkjs.create_messages(conversation_id, [
             %{text: Flirtual.Chat.match_message(), type: "SystemMessage"}
           ]) do
      {:ok, conversation}
    end
  end

  @doc "Tells someone, by email and push as they've chosen, that they matched."
  def deliver_match_notification(user, target_user, match_kind) do
    conversation_id = Flirtual.Talkjs.new_conversation_id(user, target_user)

    user =
      Ash.load!(user, [preferences: [:email_notifications, :push_notifications]],
        authorize?: false
      )

    send_email =
      user.preferences.email_notifications.matches and is_nil(user.banned_at) and
        is_nil(user.deactivated_at)

    send_push =
      user.preferences.push_notifications.matches and
        (user.apns_tokens != [] or user.fcm_tokens != [])

    options = [conversation_id: conversation_id, match_kind: match_kind, target_user: target_user]

    with true <- target_user.status == :visible,
         {:ok, _} <-
           if(send_email, do: Accounts.Email.deliver(user, :new_match, options), else: {:ok, nil}),
         {:ok, _} <-
           if(send_push, do: Accounts.Push.deliver(user, :new_match, options), else: {:ok, nil}) do
      :ok
    else
      false -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Reminds someone out of likes or browses when they reset, if they've asked to be."
  def schedule_reset_notification(%{id: user_id}, reset_at) do
    user =
      Accounts.get_user!(user_id, load: [preferences: :push_notifications], authorize?: false)

    if user.preferences.push_notifications.reminders and
         (user.apns_tokens != [] or user.fcm_tokens != []) do
      Accounts.Push.deliver(user, :daily_profiles_ready, reset_at)
    else
      {:ok, :disabled}
    end
  end
end
