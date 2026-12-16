defmodule Flirtual.Media.Image.Changes.Quarantine do
  @moduledoc """
  Copies an illegal image into quarantine before the transaction, failing the deletion if
  that fails, then logs an `image_quarantined` event, marks its flags reviewed and tells the
  moderators' Discord channel.
  """
  use Ash.Resource.Change

  alias Flirtual.{Accounts, Discord, Moderation}
  alias Flirtual.Media.{Errors, Storage}

  @impl true
  def change(changeset, _options, %{actor: moderator}) do
    changeset
    |> Ash.Changeset.before_transaction(fn changeset ->
      case Storage.quarantine(changeset.data, moderator.id) do
        {:ok, key} ->
          Ash.Changeset.put_context(changeset, :quarantine_key, key)

        :error ->
          Ash.Changeset.add_error(
            changeset,
            Errors.RetentionFailed.exception(image_id: changeset.data.id)
          )
      end
    end)
    |> Ash.Changeset.after_action(fn changeset, image ->
      owner = Accounts.get_user!(image.profile_id, authorize?: false)
      key = changeset.context.quarantine_key

      with {:ok, _} <-
             Moderation.record_event(:image_quarantined, %{
               user_id: owner.id,
               moderator_id: moderator && moderator.id,
               details: %{image_id: image.id, key: key, hash: image.hash}
             }),
           :ok <- Moderation.review_image_flags_silently(image.id, moderator && moderator.id),
           :ok <-
             Discord.deliver_webhook(:illegal_image,
               user: owner,
               moderator: moderator,
               key: key
             ) do
        {:ok, image}
      end
    end)
  end
end
