defmodule Flirtual.Moderation.Event.Queue do
  @moduledoc """
  Narrows the Mod Queue's events to what was asked for: types the viewer may see, unreviewed
  unless asked otherwise, a search over who it concerns and what it says, duplicate flags by
  the identifier they share, and the page after a cursor.
  """
  use Ash.Resource.Preparation

  require Ash.Query

  alias Flirtual.Moderation.{Cursor, Event, UserSearch}

  @impl true
  def prepare(query, _options, context) do
    order = Ash.Query.get_argument(query, :order)

    case Cursor.parse(Ash.Query.get_argument(query, :cursor)) do
      {:ok, cursor} ->
        query
        |> Ash.Query.filter(type in ^types(query, context.actor))
        |> filter_event_id(Ash.Query.get_argument(query, :event_id))
        |> filter_unreviewed(Ash.Query.get_argument(query, :reviewed))
        |> filter_search(
          String.trim(Ash.Query.get_argument(query, :search)),
          Ash.Query.get_argument(query, :reason_ids)
        )
        |> filter_duplicate_types(Ash.Query.get_argument(query, :excluded_duplicate_types))
        |> Cursor.after_cursor(cursor, "event", order)
        |> Ash.Query.sort(created_at: order, id: order)

      :error ->
        Ash.Query.add_error(
          query,
          Ash.Error.Query.InvalidArgument.exception(field: :cursor, message: "is invalid")
        )
    end
  end

  # Types default to every one the viewer may see. Without a viewer the policy refuses the read,
  # but preparations run before it.
  defp types(query, actor) do
    visible =
      if actor && :admin in actor.tags,
        do: Event.types(),
        else: Event.types() -- Event.admin_types()

    case Ash.Query.get_argument(query, :types) do
      nil -> visible
      types -> Enum.filter(types, &(&1 in visible))
    end
  end

  defp filter_event_id(query, nil), do: query
  defp filter_event_id(query, id), do: Ash.Query.filter(query, id == ^id)

  defp filter_unreviewed(query, true), do: query
  defp filter_unreviewed(query, _), do: Ash.Query.filter(query, is_nil(reviewed_at))

  defp filter_search(query, "", _), do: query

  defp filter_search(query, search, reason_ids) do
    pattern = Flirtual.Utilities.to_ilike_pattern(search)
    user_ids = UserSearch.identified_by(search)
    anonymous = Event.anonymous_types()

    Ash.Query.filter(
      query,
      (user_id in ^user_ids and type not in ^anonymous) or
        ilike(message, ^pattern) or
        reason_id in ^reason_ids or
        fragment(
          "concat_ws(' ', ?->>'flags', ?->>'context', ?->>'domain', ?->>'text', ?->>'classification', ?->>'classifications', ?->>'categories', ?->>'reason', ?->>'flags_text', ?->>'reason_text', ?->>'username') ILIKE ?",
          details,
          details,
          details,
          details,
          details,
          details,
          details,
          details,
          details,
          details,
          details,
          ^pattern
        )
    )
  end

  # "connections" is every duplicate type that isn't a profile or device identifier.
  defp filter_duplicate_types(query, []), do: query

  defp filter_duplicate_types(query, excluded) do
    connections = "connections" in excluded
    known = Event.duplicate_types()

    Ash.Query.filter(
      query,
      type != :flagged_duplicate or
        (fragment("coalesce(?->>'type', '') != ALL(?)", details, ^excluded) and
           (not (^connections) or fragment("?->>'type' = ANY(?)", details, ^known)))
    )
  end
end
