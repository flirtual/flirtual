defmodule Flirtual.Matchmaking.Block.Unblock do
  @moduledoc "Lifts the actor's block on someone; their answers and queues stay as they are."
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Flirtual.Matchmaking.{Block, Refused}

  @impl true
  def run(input, _opts, %{actor: actor}) do
    target_id = input.arguments.target_id

    case Block
         |> Ash.Query.filter(profile_id == ^actor.id and target_id == ^target_id)
         |> Ash.read_one!(authorize?: false) do
      nil ->
        {:error, Refused.exception(code: :not_blocked)}

      block ->
        Ash.destroy!(block, action: :destroy_internal, authorize?: false)

        for user_id <- [actor.id, target_id],
            do: :ok = Flirtual.Accounts.user_changed(user_id, authorize?: false)

        :ok
    end
  end
end
