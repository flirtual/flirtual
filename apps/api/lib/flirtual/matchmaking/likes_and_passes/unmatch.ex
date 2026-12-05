defmodule Flirtual.Matchmaking.LikesAndPasses.Unmatch do
  @moduledoc "Takes back the actor's answers to someone they can see, ending any match."
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Matchmaking
  alias Flirtual.Matchmaking.Refused

  @impl true
  def run(input, _opts, %{actor: user}) do
    target_id = input.arguments.target_id

    case Ash.get(Flirtual.Accounts.User, target_id, actor: user, error?: false) do
      {:ok, %{}} ->
        Matchmaking.forget_answers(user.id, target_id)

      _ ->
        {:error, Refused.exception(code: :user_not_found)}
    end
  end

  @doc "The `unmatched` signal, always: its listener checks whether they still match."
  def unmatched(input, _result),
    do: %{user_id: input.context[:private][:actor].id, target_id: input.arguments.target_id}
end
