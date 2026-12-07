defmodule Flirtual.Media.Image.Changes.RecordRemoval do
  @moduledoc """
  When a moderator deletes someone else's image: keeps a copy for the record, before the
  transaction, then logs an `image_removed` event, marks its flags reviewed and tells the
  moderators' Discord channel.
  """
  use Ash.Resource.Change

  alias Flirtual.{Accounts, Discord, Moderation}
  alias Flirtual.Media.Storage

  @impl true
  def change(changeset, _options, %{actor: %Flirtual.Accounts.User{id: actor_id} = moderator}) do
    image = changeset.data

    if :moderator in moderator.tags and image.profile_id not in [nil, actor_id] do
      changeset
      |> Ash.Changeset.before_transaction(fn changeset ->
        Ash.Changeset.put_context(changeset, :image_url, Storage.retain(image, actor_id))
      end)
      |> Ash.Changeset.after_action(fn changeset, image ->
        record(image, changeset.context.image_url, moderator)
      end)
    else
      changeset
    end
  end

  def change(changeset, _options, _context), do: changeset

  defp record(image, image_url, moderator) do
    owner = Accounts.get_user!(image.profile_id, authorize?: false)

    with {:ok, _} <-
           Moderation.record_event(:image_removed, %{
             user_id: owner.id,
             moderator_id: moderator && moderator.id,
             details: %{image_id: image.id, image_url: image_url, hash: image.hash}
           }),
         :ok <- Moderation.review_image_flags_silently(image.id, moderator && moderator.id),
         :ok <-
           Discord.deliver_webhook(:removed_image,
             user: owner,
             moderator: moderator,
             image_url: image_url
           ) do
      {:ok, image}
    end
  end
end
