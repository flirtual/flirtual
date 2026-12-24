defmodule Flirtual.Accounts.Changes.DeleteAccount do
  @moduledoc """
  Clears away what a deleted account leaves behind, in the deletion's transaction: its
  conversations, connections and image files, and, unless it was banned, the hashes and
  moderation events that would recognise it again. A banned account's image hashes outlive it,
  so a re-upload is caught. The image files are deleted by a job queued in the transaction, so
  a deletion that fails keeps them. `DeleteFromServices` removes it from other services.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.{Chat, Media, Moderation}
  alias Flirtual.Media.{Image, Storage}

  @impl true
  def change(changeset, _options, _context) do
    user = changeset.data

    changeset
    |> Ash.Changeset.before_action(fn changeset ->
      case clear(user) do
        {:ok, conversations} ->
          Ash.Changeset.put_context(changeset, :deleted_conversations, conversations)

        {:error, error} ->
          Ash.Changeset.add_error(changeset, error)
      end
    end)
    |> Ash.Changeset.after_transaction(fn
      changeset, {:ok, _} = result ->
        Chat.announce_deleted_conversations(user.id, changeset.context.deleted_conversations)
        result

      _changeset, result ->
        result
    end)
  end

  defp clear(user) do
    with {:ok, _} <- delete_files(user.id),
         :ok <- forget_identity(user),
         {:ok, conversations} <- Chat.delete_user_conversations(user.id),
         :ok <- remove_connections(user.id),
         do: {:ok, conversations}
  end

  defp forget_identity(%{banned_at: nil} = user) do
    with :ok <- Moderation.forget_hashes(user.id), do: Moderation.forget_user_events(user.id)
  end

  defp forget_identity(user) do
    with {:ok, suspension} <- Moderation.get_hash_suspension(user.id),
         do: Media.retain_user_hashes(user.id, suspension && suspension.suspended_url)
  end

  # Before `forget_identity/1`, which detaches a banned user's images from them and clears the
  # ids their files are stored under.
  defp delete_files(user_id) do
    Image
    |> Ash.Query.filter(profile_id == ^user_id)
    |> Ash.read!(authorize?: false)
    |> Enum.flat_map(&Storage.objects/1)
    |> Storage.queue_delete_objects()
  end

  # Before the user's row, whose deletion would take the connections without revoking them.
  defp remove_connections(user_id) do
    %Ash.BulkResult{status: :success} =
      Flirtual.Connections.Connection
      |> Ash.Query.filter(user_id == ^user_id)
      |> Ash.bulk_destroy!(:remove, %{}, authorize?: false, strategy: [:atomic, :stream])

    :ok
  end
end
