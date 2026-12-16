defmodule Flirtual.Matchmaking.LikesAndPasses.CloseConversation do
  @moduledoc """
  After an unmatch: closes the pair's conversation, unless they've matched again since the
  signal. Runs in a job, since TalkJS is another service.
  """
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Flirtual.{Chat, Talkjs}
  alias Flirtual.Matchmaking.LikesAndPasses

  @impl true
  def run(input, _opts, _context) do
    %{user_id: user_id, target_id: target_id} = input.arguments.signal

    cond do
      liked?(user_id, target_id) and liked?(target_id, user_id) ->
        :ok

      Chat.enabled?() ->
        with {:ok, _} <- Chat.close_between(user_id, target_id), do: :ok

      true ->
        with {:ok, _} <- Talkjs.delete_participants(user_id: user_id, target_id: target_id),
             do: :ok
    end
  end

  defp liked?(profile_id, target_id) do
    LikesAndPasses
    |> Ash.Query.filter(profile_id == ^profile_id and target_id == ^target_id and type == :like)
    |> Ash.exists?(authorize?: false)
  end
end
