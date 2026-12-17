defmodule Flirtual.Moderation.Changes.Record do
  @moduledoc """
  Records the moderation event for an action on a user's standing, in its transaction, and
  settles the events it lifts, acknowledges or makes moot. When the action emits
  `:standing_changed`, emits it with the event, for the listeners that tell Discord and the
  services that show them. The event is left in the standing's `:event` metadata, for
  `Changes.Deliver`.

  Options:

    * `type`: the event's type.
    * `event`: a function from the changeset to the event's other fields (`reason_id`,
      `message`, `automatic`, `details`). A non-automatic event names the actor as moderator.
    * `revokes`: types of the user's standing events this one lifts.
    * `acknowledges`: types of the user's standing events this one acknowledges.
    * `reviews`: `:ban` or `:warn`, for the flags the action marks reviewed.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.Moderation.{Event, Signals}

  @impl true
  def change(changeset, options, context) do
    Ash.Changeset.after_action(changeset, fn changeset, standing ->
      # Built from the changeset as the action leaves it, after its own before-action hooks.
      fields = if options[:event], do: options[:event].(changeset), else: %{}
      moderator_id = if fields[:automatic], do: nil, else: context.actor && context.actor.id

      with {:ok, event} <-
             Ash.create(
               Event,
               Map.merge(fields, %{
                 type: options[:type],
                 user_id: standing.id,
                 moderator_id: moderator_id
               }),
               action: :record,
               authorize?: false
             ),
           :ok <- settle(standing.id, :revoke, options[:revokes], %{revoker_id: moderator_id}),
           :ok <- settle(standing.id, :acknowledge, options[:acknowledges], %{}),
           :ok <- review(options[:reviews], standing.id, fields[:reason_id], moderator_id),
           :ok <- emit(changeset, standing, event) do
        {:ok, Ash.Resource.put_metadata(standing, :event, event)}
      end
    end)
  end

  defp settle(_user_id, _action, nil, _input), do: :ok

  defp settle(user_id, action, types, input) do
    Event
    |> Ash.Query.filter(user_id == ^user_id and type in ^types and is_nil(revoked_at))
    |> then(
      &if action == :acknowledge, do: Ash.Query.filter(&1, is_nil(acknowledged_at)), else: &1
    )
    |> bulk(action, input)
  end

  # A warning marks the user's keyword and bio flags reviewed.
  defp review(:warn, user_id, _reason_id, reviewer_id) do
    Event
    |> Ash.Query.filter(user_id == ^user_id and type in [:flagged_keyword, :flagged_bio])
    |> bulk(:review_silently, %{reviewer_id: reviewer_id})
  end

  # A ban marks all the user's flags reviewed except domain ones. Duplicate flags on either
  # account are marked by a duplicate ban, or by any other ban once every account named is banned.
  @duplicate_types [:flagged_duplicate, :flagged_duplicate_image, :subscription_transferred]

  defp review(:ban, user_id, reason_id, reviewer_id) do
    own = Event.reviewable_types() -- [:flagged_domain | @duplicate_types]

    with :ok <-
           Event
           |> Ash.Query.filter(user_id == ^user_id and type in ^own)
           |> bulk(:review_silently, %{reviewer_id: reviewer_id}) do
      duplicates =
        Event
        |> Ash.Query.filter(
          type in ^@duplicate_types and is_nil(reviewed_at) and
            (user_id == ^user_id or
               fragment("jsonb_exists(?->'duplicate_user_ids', ?)", details, ^user_id))
        )
        |> Ash.read!(authorize?: false)
        |> then(&if reason_id == "duplicate_account", do: &1, else: all_banned(&1, user_id))

      Event
      |> Ash.Query.filter(id in ^Enum.map(duplicates, & &1.id))
      |> bulk(:review_silently, %{reviewer_id: reviewer_id})
    end
  end

  defp review(nil, _user_id, _reason_id, _reviewer_id), do: :ok

  # The flags whose every account is banned, counting this one, whose ban is in progress.
  defp all_banned(events, banned_id) do
    user_ids =
      events
      |> Enum.flat_map(&[&1.user_id | List.wrap(&1.details["duplicate_user_ids"])])
      |> Enum.uniq()
      |> List.delete(banned_id)

    unbanned =
      Flirtual.Moderation.Standing
      |> Ash.Query.filter(id in ^user_ids and is_nil(banned_at))
      |> Ash.Query.select([:id])
      |> Ash.read!(authorize?: false)
      |> MapSet.new(& &1.id)

    Enum.reject(events, fn event ->
      Enum.any?(
        [event.user_id | List.wrap(event.details["duplicate_user_ids"])],
        &(&1 in unbanned)
      )
    end)
  end

  defp bulk(query, action, input) do
    case Ash.bulk_update(query, action, input,
           authorize?: false,
           strategy: [:atomic, :stream],
           return_errors?: true
         ) do
      %Ash.BulkResult{status: :success} -> :ok
      %Ash.BulkResult{errors: errors} -> {:error, errors}
    end
  end

  defp emit(changeset, standing, event) do
    emits? =
      Enum.any?(
        Map.get(changeset.action, :emits, []),
        &(&1.signal_module == Signals and &1.signal == :standing_changed)
      )

    if emits?,
      do:
        Ash.Signals.emit(changeset, Signals, :standing_changed, %{
          user_id: standing.id,
          event_id: event.id
        }),
      else: :ok
  end
end
