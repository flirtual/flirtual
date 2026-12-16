defmodule Flirtual.Matchmaking.Queue.Current do
  @moduledoc """
  The actor's queue in a mode. Refills it in a job when it runs low, when it's been drained and
  something has changed since, or after the daily reset while it's serving fallback.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Matchmaking
  alias Flirtual.Matchmaking.{Prospect, Queue, Refused}

  # Prospects read ahead, and kept across recomputes.
  @foresight 3

  # Prospects the app shows ahead of time.
  @visible 2

  # A recompute starts once this many people are left.
  @refresh_threshold 5

  # How long a drained queue waits before searching again.
  @exhausted_cooldown_seconds 15 * 60

  @impl true
  def run(input, _opts, %{actor: user}) do
    kind = input.arguments.kind

    cond do
      not Matchmaking.kind?(kind) ->
        {:error, Refused.exception(code: :invalid_mode)}

      Matchmaking.trial?(user) and Matchmaking.trial_exhausted?(user) ->
        {:error, Refused.exception(code: Matchmaking.trial_error(user))}

      true ->
        {:ok, state(user, kind)}
    end
  end

  @doc "The queue as its owner sees it, refilling it when it's due."
  def state(user, kind) do
    queue = Matchmaking.queue(user.id, kind)
    uncompleted = Matchmaking.uncompleted(user.id, kind, @foresight)

    remaining =
      if length(uncompleted) < @foresight, do: length(uncompleted), else: count(user, kind)

    previous = Matchmaking.last_completed(user.id, kind)
    refilling = refill_due?(queue, remaining)

    if refilling, do: Matchmaking.enqueue_compute(user.id, kind)

    %Queue.State{
      previous: previous && previous.target_id,
      next: uncompleted |> Enum.take(@visible) |> Enum.map(& &1.target_id),
      fallback: match?([%Prospect{fallback: true} | _], uncompleted),
      notice: notice(queue, uncompleted),
      limits: limits(user, queue),
      can_undo: not queue.undone and not is_nil(previous),
      pending: remaining == 0 and refilling
    }
  end

  @doc "Refills a queue in a job if it's running low, after the owner answered someone."
  def refill_if_due(user_id, kind) do
    remaining =
      Prospect
      |> Ash.Query.for_read(:uncompleted, %{profile_id: user_id, kind: kind})
      |> Ash.count!(authorize?: false)

    if refill_due?(Matchmaking.queue(user_id, kind), remaining),
      do: Matchmaking.enqueue_compute(user_id, kind)

    :ok
  end

  defp count(user, kind) do
    Prospect
    |> Ash.Query.for_read(:uncompleted, %{profile_id: user.id, kind: kind})
    |> Ash.count!(authorize?: false)
  end

  defp limits(user, queue) do
    case Matchmaking.limits(user, queue) do
      nil ->
        nil

      %{likes: likes, browses: browses, reset_at: reset_at} ->
        %Queue.Limits{
          likes: struct(Queue.Allowance, likes),
          browses: struct(Queue.Allowance, browses),
          reset_at: reset_at
        }
    end
  end

  defp refill_due?(%Queue{} = queue, remaining) do
    cond do
      # Drained recently and nothing has changed; don't search again on every read.
      exhausted?(queue) -> false
      remaining <= @refresh_threshold -> true
      # While serving fallback, look for people who fit every filter after the daily reset.
      queue.fallback_active -> computed_before_reset?(queue)
      true -> false
    end
  end

  # A drained queue re-arms on a filter change, once the cooldown elapses, or at the daily reset.
  defp exhausted?(%Queue{exhausted_at: nil}), do: false

  defp exhausted?(%Queue{exhausted_at: exhausted_at, filters_updated_at: filters_updated_at}) do
    filters_unchanged =
      is_nil(filters_updated_at) or not DateTime.after?(filters_updated_at, exhausted_at)

    same_reset_window = not DateTime.before?(exhausted_at, Matchmaking.last_reset_at())

    within_cooldown =
      DateTime.diff(DateTime.utc_now(), exhausted_at, :second) < @exhausted_cooldown_seconds

    filters_unchanged and same_reset_window and within_cooldown
  end

  defp computed_before_reset?(%Queue{computed_at: nil}), do: true

  defp computed_before_reset?(%Queue{computed_at: computed_at}),
    do: DateTime.before?(computed_at, Matchmaking.last_reset_at())

  # Shown once when the queue first serves fallback, and again after each filter change.
  defp notice(%Queue{} = queue, [%Prospect{fallback: true} = head | _]) do
    armed =
      is_nil(queue.fallback_notified_at) or
        (not is_nil(queue.filters_updated_at) and
           DateTime.before?(queue.fallback_notified_at, queue.filters_updated_at))

    computed_since_filter_change =
      is_nil(queue.filters_updated_at) or
        not DateTime.before?(head.created_at, queue.filters_updated_at)

    if armed and computed_since_filter_change, do: :fallback
  end

  defp notice(_queue, _uncompleted), do: nil
end
