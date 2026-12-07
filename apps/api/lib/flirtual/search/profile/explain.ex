defmodule Flirtual.Search.Profile.Explain do
  @moduledoc """
  For debugging: what `Flirtual.Matchmaking.Query` plans for the actor's next refill in a mode,
  and the people it finds, best first, with their scores.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Accounts.User
  alias Flirtual.Matchmaking.Query
  alias Flirtual.Search.Profile

  @impl true
  def run(input, _opts, %{actor: %User{} = actor}) do
    %{kind: kind, fallback: fallback} = input.arguments
    viewer = Ash.load!(actor, Query.load(), lazy?: true, authorize?: false)
    plan = Query.build(viewer, kind, fallback: fallback)

    with {:ok, documents} <-
           Profile
           |> Ash.Query.for_read(:prospects, %{
             viewer: viewer,
             kind: kind,
             fallback: fallback,
             exclude_ids: plan.exclude_ids,
             size: plan.size
           })
           |> Ash.read(authorize?: false) do
      {:ok,
       %{
         plan: %{
           kind: plan.kind,
           fallback: plan.fallback,
           size: plan.size,
           exclude_ids: plan.exclude_ids,
           filters: Enum.map(plan.filters, &inspect/1),
           factors: Enum.map(plan.factors, &inspect/1)
         },
         results: Enum.map(documents, &%{user_id: &1.uid, score: &1.score})
       }}
    end
  end
end
