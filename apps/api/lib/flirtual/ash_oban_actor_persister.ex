defmodule Flirtual.AshObanActorPersister do
  @moduledoc """
  Stores the actor of an action in the AshOban jobs it starts, as the user's id, and loads it
  again when the job runs. A user deleted in between loads as no actor, so the job still runs,
  and policies treat it as anonymous: listeners that clean up after a deletion must not need one.
  """
  use AshOban.ActorPersister

  alias Flirtual.Accounts
  alias Flirtual.Accounts.User

  @impl true
  def store(%User{id: id}), do: %{"type" => "user", "id" => id}

  @impl true
  def lookup(%{"type" => "user", "id" => id}), do: Accounts.get_actor(id)

  def lookup(nil), do: {:ok, nil}
end
