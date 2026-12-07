defmodule Flirtual.Accounts.Changes.DeleteAccount do
  @moduledoc """
  Clears away what a deleted account leaves behind, in the deletion's transaction: its
  conversations, connections and image files, and, unless it was banned, the hashes and
  moderation events that would recognise it again. A banned account's image hashes outlive it,
  so a re-upload is caught.

  `by: :user` records the exit survey from the `reason` and `comment` arguments; `by: :admin`
  records the deletion against the admin who did it, when there is one. Services outside the
  database hear of it from `user_deleted`, in jobs of their own.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.{Chat, Discord, Media, Moderation}
  alias Flirtual.Data.DeleteReason
  alias Flirtual.Media.{Image, Storage}

  import Flirtual.Utilities, only: [get_years_since: 1]

  @impl true
  def init(options) do
    if options[:by] in [:user, :admin],
      do: {:ok, options},
      else: {:error, "by must be :user or :admin"}
  end

  @impl true
  def change(changeset, options, context) do
    # Read before the row goes: the survey and the announcements describe who it was.
    user =
      Ash.load!(changeset.data, [preferences: :privacy, profile: :preferences], authorize?: false)

    changeset
    |> Ash.Changeset.before_action(fn changeset ->
      case clear(user) do
        {:ok, conversations} ->
          Ash.Changeset.put_context(changeset, :deleted_conversations, conversations)

        {:error, error} ->
          Ash.Changeset.add_error(changeset, error)
      end
    end)
    |> Ash.Changeset.after_action(fn _changeset, record ->
      with :ok <- record(options[:by], user, changeset, context.actor), do: {:ok, record}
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
    with :ok <- forget_identity(user),
         {:ok, _} <- delete_files(user.id),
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

  defp record(:user, user, changeset, _actor) do
    reason = DeleteReason.get(Ash.Changeset.get_argument(changeset, :reason))
    comment = Ash.Changeset.get_argument(changeset, :comment) || ""

    with {:ok, _} <-
           Moderation.record_event(:exit_survey, %{
             reason_id: reason.id,
             message: comment,
             details: survey_details(user)
           }),
         do: Discord.deliver_webhook(:exit_survey, user: user, reason: reason, comment: comment)
  end

  defp record(:admin, _user, _changeset, nil), do: :ok

  defp record(:admin, user, _changeset, moderator) do
    with {:ok, _} <-
           Moderation.record_event(:deleted, %{user_id: user.id, moderator_id: moderator.id}),
         do: Discord.deliver_webhook(:admin_deleted, user: user, moderator: moderator)
  end

  defp survey_details(user) do
    if user.preferences.privacy.analytics do
      %{
        age: get_years_since(user.born_at),
        gender_ids: user.profile.genders |> Enum.map(& &1.id),
        looking_for_ids: user.profile.preferences.genders |> Enum.map(& &1.id)
      }
    else
      %{}
    end
  end
end
