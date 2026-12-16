defmodule Flirtual.Moderation.Event.Repeated do
  @moduledoc """
  Whether the same flag was already raised since the user last acknowledged a warning, so it
  isn't raised twice. Each key of `identity` must hold the same value in the flag's details;
  lists compare as sets.
  """
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Flirtual.Moderation.Event

  @impl true
  def run(input, _options, _context) do
    %{user_id: user_id, type: type, identity: identity} = input.arguments
    identity = identity |> Jason.encode!() |> Jason.decode!()

    Event
    |> Ash.Query.filter(
      user_id == ^user_id and type == ^type and
        fragment("? @> ?::jsonb", details, ^identity) and
        fragment(
          "NOT EXISTS (SELECT 1 FROM jsonb_each(?::jsonb) AS identity WHERE NOT identity.value @> (? -> identity.key))",
          ^identity,
          details
        ) and
        not exists(
          Event,
          type == :warn_acknowledged and user_id == parent(user_id) and
            created_at >= parent(created_at)
        )
    )
    |> Ash.exists(authorize?: false)
  end
end
