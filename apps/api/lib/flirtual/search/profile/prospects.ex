defmodule Flirtual.Search.Profile.Prospects do
  @moduledoc """
  Narrows `:prospects` to the people `Flirtual.Matchmaking.Query` plans for the viewer, sorted
  by their score.
  """
  use Ash.Resource.Preparation

  require Ash.Query

  import Ash.Expr

  alias Flirtual.Matchmaking.Query
  alias Flirtual.Search.{Document, Score}

  @impl true
  def prepare(query, _opts, _context) do
    %{viewer: viewer, kind: kind, fallback: fallback, exclude_ids: exclude_ids, size: size} =
      query.arguments

    plan = Query.build(viewer, kind, fallback: fallback, exclude_ids: exclude_ids, size: size)

    score = %{
      factors: plan.factors,
      liked_me_ids: plan.liked_me_ids,
      now: System.os_time(:second)
    }

    query
    |> Ash.Query.filter(id not in ^Enum.map(plan.exclude_ids, &Document.hash/1))
    |> then(&Enum.reduce(plan.filters, &1, fn filter, query -> filter(query, filter) end))
    |> Ash.Query.load(score: score)
    |> Ash.Query.sort(score: {score, :desc})
    |> Ash.Query.limit(size)
    |> Ash.Query.set_context(%{data_layer: %{option: [max_matches: max(size, 1000)]}})
  end

  defp filter(query, {:term, field, value}),
    do: Ash.Query.filter(query, ^ref(Score.field_name(field)) == ^value)

  defp filter(query, {:terms, field, values}),
    do: Ash.Query.filter(query, ^Score.matches(field, values))

  defp filter(query, {:none_of, field, values}),
    do: Ash.Query.filter(query, not (^Score.matches(field, values)))

  defp filter(query, {:range, field, bounds}) do
    Enum.reduce(bounds, query, fn
      {:lte, value}, query ->
        Ash.Query.filter(query, ^ref(Score.field_name(field)) <= ^Document.unix(value))

      {:gte, value}, query ->
        Ash.Query.filter(query, ^ref(Score.field_name(field)) >= ^Document.unix(value))
    end)
  end
end
