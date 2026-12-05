defmodule Flirtual.Matchmaking.Queue.DismissNotice do
  @moduledoc "Hides the fallback notice until the actor's filters next change."
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Matchmaking
  alias Flirtual.Matchmaking.Refused

  @impl true
  def run(input, _opts, %{actor: user}) do
    kind = input.arguments.kind

    if Matchmaking.kind?(kind) do
      user.id
      |> Matchmaking.open_queue!(kind)
      |> Ash.update!(%{fallback_notified_at: DateTime.utc_now()}, action: :set, authorize?: false)

      :ok
    else
      {:error, Refused.exception(code: :invalid_mode)}
    end
  end
end
