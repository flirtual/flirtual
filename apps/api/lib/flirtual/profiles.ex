defmodule Flirtual.Profiles do
  @moduledoc """
  Profiles and what they're matched on. The Ash domain for them, beside the Ecto context for
  images that `Flirtual.Media` replaces.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain]

  rest do
    routes do
      base_route "/profiles", Flirtual.Profiles.Profile do
        get :by_user, route: "/:user_id", operation_id: "getProfile"
        patch :update, route: "/:user_id"

        patch :update_personality,
          route: "/:user_id/personality",
          operation_id: "updateProfilePersonality"

        patch :update_colors,
          route: "/:user_id/colors",
          operation_id: "updateProfileColors"

        patch :update_geolocation,
          route: "/:user_id/geolocation",
          operation_id: "updateProfileGeolocation"

        patch :update_prompts,
          route: "/:user_id/prompts",
          operation_id: "updateProfilePrompts"

        patch :update_custom_weights,
          route: "/:user_id/custom_weights",
          operation_id: "updateProfileCustomWeights"

        patch :update_advanced_filters,
          route: "/:user_id/advanced_filters",
          operation_id: "updateProfileAdvancedFilters"
      end

      base_route "/profiles", Flirtual.Profiles.ProfilePreferences do
        patch :update, route: "/:profile_id/preferences"
      end
    end
  end

  resources do
    resource Flirtual.Profiles.Profile do
      define :get_profile, action: :by_user, args: [:user_id]
      define :update_profile, action: :update
      define :update_personality
      define :update_colors
      define :reset_colors
      define :update_geolocation, args: [:longitude, :latitude]
      define :update_prompts, args: [:prompts]
      define :update_custom_weights, args: [:custom_weights]
      define :update_advanced_filters, args: [:advanced_filters]
    end

    resource Flirtual.Profiles.Prompt

    resource Flirtual.Profiles.ProfilePreferences do
      define :update_preferences, action: :update
    end

    resource Flirtual.Profiles.CustomWeights
    resource Flirtual.Profiles.AdvancedFilter
  end

  import Ecto.Query
  import Ecto.Changeset

  import Flirtual.Utilities
  import Flirtual.Utilities.Changeset

  alias Flirtual.{LegacyShortUUID, ObanWorkers, Repo, User}
  alias Flirtual.User.Profile
  alias Flirtual.User.Profile.{Block, Image}

  def create_images(%Profile{} = profile, files) do
    Repo.transaction(fn ->
      now = DateTime.truncate(DateTime.utc_now(), :second)

      image_count = Kernel.length(profile.images)

      files
      |> Enum.map(fn file ->
        {file,
         if(is_shortuuid(file["id"]),
           do:
             Image
             |> where(id: ^file["id"], profile_id: ^profile.user_id)
             |> Repo.one(),
           else: nil
         )}
      end)
      # Drop stale images that were deleted elsewhere while the page was open.
      |> Enum.reject(fn {file, image} -> is_nil(image) and is_shortuuid(file["id"]) end)
      |> Enum.with_index()
      |> Enum.map(fn
        {{_, %Image{} = image}, _} -> {:ok, image}
        {{file, nil}, file_idx} -> attach_file(profile, file, image_count + file_idx, now)
      end)
      |> Enum.map(fn
        {:ok, image} -> image
        {:error, reason} -> Repo.rollback(reason)
      end)
    end)
  end

  defp attach_file(%Profile{} = profile, file, order, now, retry? \\ true) do
    if not upload_key?(file["id"]), do: Repo.rollback({:bad_request, :invalid_image_id})

    existing_images =
      Image
      |> where(original_file: ^file["id"])
      |> order_by([image], desc: image.created_at)
      |> Repo.all()

    # Retained hash rows must stay frozen, never attach to a profile.
    if Enum.any?(existing_images, &(not is_nil(&1.suspended_url))),
      do: Repo.rollback({:unprocessable_entity, :image_retained})

    if Enum.any?(existing_images, &(&1.profile_id not in [nil, profile.user_id])),
      do: Repo.rollback({:forbidden, :missing_permission})

    attrs = %{
      profile_id: profile.user_id,
      order: order,
      updated_at: now,
      author_id: file["author_id"],
      author_name: file["author_name"],
      world_id: file["world_id"],
      world_name: file["world_name"]
    }

    changeset =
      case existing_images do
        [] ->
          Image.changeset(
            %Image{},
            Map.merge(attrs, %{
              id: LegacyShortUUID.generate(),
              original_file: file["id"],
              created_at: now
            })
          )

        [image | _] ->
          Image.changeset(image, attrs)
      end

    case Repo.insert_or_update(changeset, mode: :savepoint) do
      {:ok, image} ->
        Image.Moderation.enqueue_scan(image)
        if file["stereo"] == true, do: Image.Moderation.enqueue_spatial(image)
        {:ok, image}

      {:error, changeset} = error ->
        # Lost the insert race against variant processing; adopt its row.
        if retry? and Image.original_file_conflict?(changeset),
          do: attach_file(profile, file, order, now, false),
          else: error
    end
  end

  defp upload_key?(key) when is_binary(key), do: Ecto.UUID.cast(key) == {:ok, key}
  defp upload_key?(_), do: false

  def update_images(%Profile{} = profile, image_ids) do
    Repo.transaction(fn repo ->
      with {:ok, _} <-
             cast_arbitrary(
               %{
                 images: {:array, :string}
               },
               %{images: image_ids}
             )
             |> validate_length(:images, min: 1, max: 15)
             |> apply_action(:update),
           images <-
             Enum.map(profile.images, fn image ->
               new_order = Enum.find_index(image_ids, &(&1 === image.id))

               change(image, order: new_order)
               |> then(fn changeset ->
                 with {:ok, image} <-
                        if(get_field(changeset, :order) !== nil,
                          do: changeset |> repo.update(),
                          else: changeset |> repo.delete()
                        ) do
                   image
                 else
                   {:error, reason} -> Repo.rollback(reason)
                   reason -> Repo.rollback(reason)
                 end
               end)
             end)
             |> Enum.filter(&(&1.order !== nil)),
           {:ok, _} <-
             profile.images |> Enum.reject(&(&1.id in image_ids)) |> Image.queue_delete_objects(),
           user = User.get(profile.user_id),
           {:ok, _} <- User.update_status(user),
           {:ok, _} <-
             ObanWorkers.update_user(profile.user_id, [:search_index, :talkjs]) do
        images
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def has_image_in_world?(user_id, world_id)
      when is_binary(user_id) and is_binary(world_id) do
    Image
    |> where(profile_id: ^user_id, world_id: ^world_id)
    |> Repo.exists?()
  end

  def list_by_world(user_id, world_id) when is_binary(user_id) and is_binary(world_id) do
    profile_ids =
      Image
      |> join(:inner, [image], user in User, on: user.id == image.profile_id)
      |> join(:left, [image, _], block in Block,
        on:
          (block.profile_id == ^user_id and block.target_id == image.profile_id) or
            (block.profile_id == image.profile_id and block.target_id == ^user_id)
      )
      |> where([image, _, _], image.world_id == ^world_id)
      |> where([image, _, _], image.profile_id != ^user_id)
      |> where([_, user, _], user.status == ^:visible)
      |> where([_, _, block], is_nil(block.profile_id))
      |> maybe_require_external_id()
      |> group_by([image, _, _], image.profile_id)
      |> order_by([image, _, _], desc: max(image.created_at))
      |> limit(50)
      |> select([image, _, _], image.profile_id)
      |> Repo.all()

    Image
    |> where([image], image.profile_id in ^profile_ids)
    |> where([image], image.world_id == ^world_id)
    |> maybe_require_external_id()
    |> order_by([image], desc: image.created_at)
    |> Repo.all()
    |> Enum.group_by(& &1.profile_id)
    |> Enum.sort_by(fn {_, [first | _]} -> first.created_at end, {:desc, DateTime})
  end

  if Mix.env() == :dev do
    defp maybe_require_external_id(query), do: query
  else
    defp maybe_require_external_id(query),
      do: where(query, [image], not is_nil(image.external_id))
  end
end
