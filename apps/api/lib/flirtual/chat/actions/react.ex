defmodule Flirtual.Chat.Actions.React do
  @moduledoc """
  Adds or removes the actor's reaction to a message. A message holds at most 20 different
  emoji; a change takes the next `seq` as its `version`.
  """
  use Ash.Resource.Actions.Implementation

  import Ecto.Query

  alias Flirtual.Chat.{Broadcast, Message, Reaction, Sequence, Writer}
  alias Flirtual.Chat.Actions.Revise
  alias Flirtual.Repo

  @max_reactions 20

  @impl true
  def run(input, _options, %{actor: actor}) do
    %{conversation_id: conversation_id, id: message_id, emoji: emoji, add: add?} =
      input.arguments

    with :ok <- Writer.check(actor, :action),
         true <- valid_emoji?(emoji) || Writer.error(:invalid_emoji) do
      result =
        Repo.transaction(fn ->
          Sequence.lock!(conversation_id)

          message =
            case Revise.find(conversation_id, message_id) do
              %Message{deleted_at: nil} = message -> message
              _ -> Repo.rollback(:message_not_found)
            end

          changed = if add?, do: add(message, actor, emoji), else: remove(message, actor, emoji)

          if changed > 0, do: {:changed, Revise.touch!(message, %{})}, else: {:unchanged, message}
        end)

      case result do
        {:ok, {:changed, message}} ->
          Broadcast.message(message)
          {:ok, message}

        {:ok, {:unchanged, message}} ->
          {:ok, message}

        {:error, reason} ->
          Writer.error(reason)
      end
    end
  end

  defp add(%Message{} = message, actor, emoji) do
    emojis = message.reactions |> Enum.map(& &1.emoji) |> Enum.uniq()

    if emoji not in emojis and length(emojis) >= @max_reactions,
      do: Repo.rollback(:too_many_reactions)

    {count, _} =
      Repo.insert_all(
        Reaction,
        [
          %{
            message_id: message.id,
            user_id: actor.id,
            emoji: emoji,
            created_at: DateTime.utc_now()
          }
        ],
        on_conflict: :nothing
      )

    count
  end

  defp remove(%Message{} = message, actor, emoji) do
    {count, _} =
      Reaction
      |> where(message_id: ^message.id, user_id: ^actor.id, emoji: ^emoji)
      |> Repo.delete_all()

    count
  end

  defp valid_emoji?(emoji) when is_binary(emoji) do
    String.match?(emoji, ~r/\A:\w{1,32}:\z/) or
      (byte_size(emoji) <= 64 and String.length(emoji) == 1 and
         not String.match?(emoji, ~r/\A[\p{L}\p{N}\p{Z}\p{C}\p{P}]\z/u))
  end

  defp valid_emoji?(_), do: false
end
