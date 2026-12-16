defmodule Flirtual.Moderation.Report.Queue do
  @moduledoc """
  Narrows the Mod Queue's reports: open unless asked otherwise, against or by one user, leaving
  out indefinitely shadowbanned targets unless asked, a search over who was reported and why,
  and the page after a cursor.
  """
  use Ash.Resource.Preparation

  require Ash.Query

  alias Flirtual.Moderation.{Cursor, UserSearch}

  @impl true
  def prepare(query, _options, _context) do
    argument = &Ash.Query.get_argument(query, &1)
    order = argument.(:order)

    case Cursor.parse(argument.(:cursor)) do
      {:ok, cursor} ->
        query
        |> Ash.Query.filter(not is_nil(target_id))
        |> then(&if argument.(:reviewed), do: &1, else: Ash.Query.filter(&1, status == :open))
        |> then(
          &if argument.(:indef_shadowbanned),
            do: &1,
            else: Ash.Query.filter(&1, is_nil(target.indef_shadowbanned_at))
        )
        |> then(
          &if id = argument.(:target_id), do: Ash.Query.filter(&1, target_id == ^id), else: &1
        )
        |> then(&if id = argument.(:user_id), do: Ash.Query.filter(&1, user_id == ^id), else: &1)
        |> filter_search(String.trim(argument.(:search)), argument.(:reason_ids))
        |> Cursor.after_cursor(cursor, "report", order)
        |> Ash.Query.sort(created_at: order, id: order)

      :error ->
        Ash.Query.add_error(
          query,
          Ash.Error.Query.InvalidArgument.exception(field: :cursor, message: "is invalid")
        )
    end
  end

  defp filter_search(query, "", _), do: query

  defp filter_search(query, search, reason_ids) do
    pattern = Flirtual.Utilities.to_ilike_pattern(search)
    target_ids = UserSearch.identified_by(search)

    Ash.Query.filter(
      query,
      target_id in ^target_ids or ilike(message, ^pattern) or reason_id in ^reason_ids
    )
  end
end
