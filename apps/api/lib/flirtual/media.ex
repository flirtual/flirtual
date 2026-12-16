defmodule Flirtual.Media do
  @moduledoc """
  Profile images, their variants and their classification. The pipeline is in the root
  AGENTS.md ("Image uploads"); `Flirtual.Media.Image` walks through its actions.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain, Ash.Policy.Authorizer]

  require Ash.Query

  alias Flirtual.Media.{Image, Storage}

  rest do
    routes do
      base_route "/profiles/:profile_id/images", Image do
        param :image_id

        put :set_profile_images, route: "/", operation_id: "setProfileImages", body: :images
        delete :destroy, operation_id: "deleteImage"
      end

      base_route "/media", Image do
        param :image_id

        post :create_upload, route: "/uploads", operation_id: "createImageUpload"
        post :record_variants, route: "/variants", operation_id: "recordImageVariants"
        get :read, route: "/images/:image_id", operation_id: "getImage"
      end

      base_route "/moderation/images", Image do
        param :image_id

        post :search, route: "/search", operation_id: "searchImages"
        index :similar, route: "/:image_id/similar", operation_id: "listSimilarImages"
        delete :quarantine, operation_id: "quarantineImage"
      end

      base_route "/vrchat/worlds/:world_id/images", Image do
        index :in_world, route: "/", operation_id: "listWorldImages"
      end
    end
  end

  resources do
    resource Image
  end

  policies do
    policy always() do
      authorize_if Flirtual.Checks.ActorNotBanned
    end
  end

  @doc """
  Refreshes what depends on a user's images: their status (a profile needs one to be
  visible) and their search and TalkJS documents.
  """
  def refresh_owner(user_id) do
    with %Flirtual.Accounts.User{} = user <-
           Flirtual.Accounts.get_user!(user_id, authorize?: false, not_found_error?: false),
         {:ok, _} <- Flirtual.Accounts.recompute_status(user),
         :ok <- Flirtual.Accounts.user_changed(user_id, authorize?: false) do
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
