defmodule Flirtual.Chat.Sequence do
  @moduledoc """
  Numbers a conversation's changes. Each change locks the conversation's row (`FOR UPDATE`)
  and takes the next `seq`, held until its transaction commits, so changes are numbered in the
  order they commit and a client that has seen version `n` has seen everything before it.
  """
  import Ecto.Query

  alias Flirtual.Chat.Conversation
  alias Flirtual.Repo

  @doc "Locks the conversation for the rest of the transaction, and returns its `seq`."
  def lock!(conversation_id) do
    Conversation
    |> where(id: ^conversation_id)
    |> lock("FOR UPDATE")
    |> select([conversation], conversation.seq)
    |> Repo.one!()
  end

  @doc "Takes the conversation's next `seq`, setting `set` on it too."
  def next!(conversation_id, set \\ []) do
    {1, [seq]} =
      Conversation
      |> where(id: ^conversation_id)
      |> select([conversation], conversation.seq)
      |> Repo.update_all(inc: [seq: 1], set: [updated_at: DateTime.utc_now()] ++ set)

    seq
  end
end
