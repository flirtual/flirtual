defmodule Flirtual.Media.Image.Changes.Classify do
  @moduledoc """
  The `:classify` action. Before the transaction it asks the classification service, reads
  what moderation already knows and decides (`Flirtual.Media.Classification.decide/2`),
  keeping a copy of the image if the decision reports it. Inside, it stores the hash and
  performs the decision: flag events and Discord pings, or deleting a re-upload of a removed
  image.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.{Accounts, Discord, Moderation}
  alias Flirtual.Accounts.User
  alias Flirtual.Media.{Classification, Errors, Image, Storage}

  @impl true
  def change(changeset, _options, _context) do
    changeset
    |> Ash.Changeset.before_transaction(&classify/1)
    |> Ash.Changeset.before_action(fn changeset ->
      case List.keyfind(changeset.context.classification.effects, :set_hash, 0) do
        {:set_hash, hash} -> Ash.Changeset.force_change_attribute(changeset, :hash, hash)
        nil -> changeset
      end
    end)
    |> Ash.Changeset.after_action(fn changeset, image ->
      perform(changeset.context, image)
    end)
  end

  defp classify(changeset) do
    image = changeset.data

    with {:ok, result} <- Classification.classify(Storage.url(image, "full")),
         effects = Classification.decide(result, facts(image, result)),
         {:ok, retained} <- retain(image, effects) do
      Ash.Changeset.put_context(changeset, :classification, %{
        classifications: result.classifications,
        effects: effects,
        retained: retained
      })
    else
      {:error, %Req.TransportError{}} ->
        snooze(changeset)

      {:error, {:classify_failed, status}} when status in 502..504 ->
        snooze(changeset)

      {:error, reason} ->
        Ash.Changeset.add_error(changeset, "classification failed: #{inspect(reason)}")
    end
  end

  defp snooze(changeset),
    do: Ash.Changeset.add_error(changeset, AshOban.Errors.SnoozeJob.exception(snooze_for: 30))

  # What the database already says about an image with these hashes.
  defp facts(%Image{} = image, %{hash: hash, flipped: flipped}) do
    query_hashes = Enum.uniq(Enum.filter([hash, flipped], &is_integer/1))

    if query_hashes == [] do
      %{removals: [], matches: [], match_distance: nil, repeated: []}
    else
      matches = duplicates(image, query_hashes)

      %{
        removals:
          image.profile_id
          |> Moderation.list_removed_images!()
          |> Enum.map(&{&1, distance(query_hashes, &1.details["hash"])})
          |> Enum.filter(fn {_, distance} -> distance <= Classification.duplicate_threshold() end),
        matches: matches,
        match_distance: matches |> Enum.map(& &1.distance) |> Enum.min(fn -> nil end),
        repeated:
          Enum.filter(
            [:flagged_image, :flagged_duplicate_image],
            &Moderation.flag_repeated!(image.profile_id, &1, %{image_id: image.id})
          )
      }
    end
  end

  defp distance(query_hashes, hash) when is_integer(hash),
    do: Classification.min_distance(query_hashes, hash)

  defp distance(_, _), do: 64

  # Close images on other profiles, and identical ones kept from banned accounts, closest first.
  defp duplicates(image, query_hashes) do
    Image
    |> Ash.Query.filter(
      id != ^image.id and
        (is_nil(profile_id) or profile_id != ^image.profile_id) and
        distance(hashes: ^query_hashes) <= ^Classification.duplicate_threshold()
    )
    |> Ash.Query.load(distance: %{hashes: query_hashes})
    |> Ash.Query.sort([{:distance, {%{hashes: query_hashes}, :asc}}])
    |> Ash.read!(authorize?: false)
    |> Enum.reject(&(is_nil(&1.profile_id) and &1.distance > 0))
  end

  defp retain(image, effects) do
    cond do
      match?([{:remove_reupload, %{type: :image_quarantined}, _}], effects) ->
        case Storage.quarantine(image, nil) do
          {:ok, key} -> {:ok, key}
          :error -> {:error, Errors.RetentionFailed.exception(image_id: image.id)}
        end

      Enum.any?(effects, &(elem(&1, 0) in [:remove_reupload, :flag, :duplicate])) ->
        {:ok, Storage.retain(image, nil)}

      true ->
        {:ok, nil}
    end
  end

  defp perform(%{classification: classification}, image) do
    case Accounts.get_user!(image.profile_id, authorize?: false, not_found_error?: false) do
      %User{} = owner -> perform(classification, image, owner)
      # The profile went away meanwhile, and the image with it.
      nil -> {:ok, image}
    end
  end

  defp perform(classification, image, owner) do
    classification.effects
    |> Enum.reduce_while({:ok, image}, fn effect, {:ok, image} ->
      case perform(effect, image, owner, classification) do
        :ok -> {:cont, {:ok, image}}
        {:ok, _} -> {:cont, {:ok, image}}
        error -> {:halt, error}
      end
    end)
  end

  defp perform({:set_hash, _}, _image, _owner, _classification), do: :ok

  defp perform({:flag, category}, image, owner, classification) do
    with {:ok, _} <-
           Moderation.record_event(:flagged_image, %{
             user_id: owner.id,
             details:
               with_image_url(
                 %{
                   image_id: image.id,
                   classification: to_string(category),
                   classifications: Classification.flagged_tags(classification.classifications)
                 },
                 classification.retained
               )
           }) do
      Discord.deliver_webhook(:flagged_image,
        user: owner,
        image: image,
        classifications: classification.classifications,
        type: category
      )
    end
  end

  defp perform({:duplicate, matches, distance}, image, owner, classification) do
    closest = Enum.take(matches, 3)

    with {:ok, _} <-
           Moderation.record_event(:flagged_duplicate_image, %{
             user_id: owner.id,
             details:
               with_image_url(
                 %{
                   image_id: image.id,
                   distance: distance,
                   match_image_ids: Enum.map(closest, & &1.id),
                   duplicate_user_ids:
                     matches |> Enum.map(& &1.profile_id) |> Enum.reject(&is_nil/1) |> Enum.uniq()
                 },
                 classification.retained
               )
           }) do
      Discord.deliver_webhook(:duplicate_image,
        user: owner,
        image: image,
        matches: closest,
        duplicates: duplicate_profiles(matches),
        distance: distance
      )
    end
  end

  defp perform({:remove_reupload, removal, distance}, image, owner, classification) do
    details = %{
      image_id: image.id,
      hash: image.hash,
      distance: distance,
      match_event_id: removal.id
    }

    with :ok <- record_reupload(removal.type, owner, details, classification.retained) do
      Ash.destroy(image, action: :destroy, authorize?: false, return_destroyed?: true)
    end
  end

  defp record_reupload(:image_quarantined, owner, details, key) do
    with {:ok, _} <-
           Moderation.record_event(:image_quarantined, %{
             user_id: owner.id,
             automatic: true,
             details: Map.put(details, :key, key)
           }) do
      Discord.deliver_webhook(:reuploaded_illegal_image, user: owner, key: key)
    end
  end

  defp record_reupload(:image_removed, owner, details, image_url) do
    with {:ok, _} <-
           Moderation.record_event(:image_removed, %{
             user_id: owner.id,
             automatic: true,
             details: Map.put(details, :image_url, image_url)
           }) do
      Discord.deliver_webhook(:reuploaded_image, user: owner, image_url: image_url)
    end
  end

  defp with_image_url(details, url) when is_binary(url), do: Map.put(details, :image_url, url)
  defp with_image_url(details, _), do: details

  # The profiles a duplicate matched, as Discord markdown.
  defp duplicate_profiles(matches) do
    {named, anonymous} =
      Enum.split_with(matches, &(not is_nil(&1.profile_id) or not is_nil(&1.suspended_url)))

    named =
      named
      |> Enum.map(fn
        %Image{profile_id: id} when not is_nil(id) -> {:user, id}
        %Image{suspended_url: url} -> {:banned, url}
      end)
      |> Enum.uniq()
      |> Enum.map(fn
        {:user, id} ->
          case Accounts.get_user!(id, authorize?: false, not_found_error?: false) do
            %User{} = user ->
              Discord.md_display_name(user)

            _ ->
              url = Application.fetch_env!(:flirtual, :frontend_origin) |> URI.merge("/#{id}")
              "[#{id}](#{url})"
          end

        {:banned, url} ->
          "[Banned user](#{url})"
      end)

    anonymous =
      case length(anonymous) do
        0 -> []
        1 -> ["Banned user (not found)"]
        n -> ["#{n}x Banned user (not found)"]
      end

    named ++ anonymous
  end

  defmodule Enqueue do
    @moduledoc """
    Queues classification once an image has both variants and a profile, if the classification
    service is configured. The job runs without an actor: classification is the system's.
    """
    use Ash.Resource.Change

    @impl true
    def change(changeset, _options, _context) do
      Ash.Changeset.after_action(changeset, fn _changeset, image ->
        if is_binary(image.external_id) and not is_nil(image.profile_id) and
             Flirtual.Media.Classification.enabled?(),
           do: AshOban.run_trigger(image, :classify)

        {:ok, image}
      end)
    end
  end
end
