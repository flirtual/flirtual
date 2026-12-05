defmodule Flirtual.Media do
  @moduledoc """
  Profile images, their variants and their classification. The pipeline is in the root
  AGENTS.md ("Image uploads"); `Flirtual.Media.Image` walks through its actions.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain]

  require Ash.Query

  alias Flirtual.Media.{Image, Storage}

  rest do
    routes do
      base_route "/images", Image do
        get :read
        post(:create_upload, route: "/uploads", operation_id: "createImageUpload")
        post(:set_profile_images, route: "/profile", operation_id: "setProfileImages")
        post(:record_variants, route: "/variants", operation_id: "recordImageVariants")
        post(:search, route: "/search", operation_id: "searchImages")
        index :similar, route: "/:image_id/similar", operation_id: "listSimilarImages"
        index :in_world, route: "/worlds/:world_id", operation_id: "listWorldImages"
        delete(:destroy, operation_id: "deleteImage")
        delete(:quarantine, route: "/:id/illegal", operation_id: "quarantineImage")
      end
    end
  end

  resources do
    resource Image do
      define :retain_image_hash, action: :retain_hash, args: [:suspended_url]
    end
  end

  @doc """
  Refreshes what depends on a user's images: their status (a profile needs one to be
  visible) and their search and TalkJS documents.
  """
  def refresh_owner(user_id) do
    with %Flirtual.User{} = user <- Flirtual.Users.get(user_id),
         {:ok, _} <- Flirtual.User.update_status(user),
         {:ok, _} <- Flirtual.ObanWorkers.update_user(user_id, [:search_index, :talkjs]) do
      :ok
    else
      nil -> :ok
      error -> error
    end
  end

  @doc "Deletes every file of a deleted user's images now."
  def delete_user_files(user_id) do
    Image
    |> Ash.Query.filter(profile_id == ^user_id)
    |> Ash.read!(authorize?: false)
    |> Storage.delete_user_objects()
  end

  @doc """
  Keeps a banned user's image hashes past their account, detached from it, with where the
  ban was announced, so `:classify` catches a re-upload elsewhere.
  """
  def retain_user_hashes(user_id, suspended_url) do
    Image
    |> Ash.Query.filter(profile_id == ^user_id and not is_nil(hash))
    |> Ash.bulk_update!(:retain_hash, %{suspended_url: suspended_url},
      authorize?: false,
      strategy: [:atomic, :stream],
      return_errors?: true
    )

    :ok
  end
end
