defmodule Flirtual.Media.Image.Actions.SetProfileImages do
  @moduledoc """
  Makes the actor's profile hold exactly the given images, in order. Runs every write as the
  actor, so each image's own policies still decide.
  """
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Flirtual.Media.Image

  @impl true
  def run(input, _options, %{actor: %Flirtual.Accounts.User{id: user_id} = actor}) do
    options = [actor: actor, domain: Flirtual.Media]

    with {:ok, items} <- parse(input.arguments.images),
         {:ok, current} <-
           Image |> Ash.Query.filter(profile_id == ^user_id) |> Ash.read(options),
         current_by_id = Map.new(current, &{&1.id, &1}),
         # Ids no longer on the profile were deleted elsewhere while the page was open.
         items = Enum.filter(items, &on_profile?(&1, current_by_id)),
         {:ok, images} <- place(items, current_by_id, options),
         kept = MapSet.new(images, & &1.id),
         :ok <- remove(Enum.reject(current, &MapSet.member?(kept, &1.id)), options),
         :ok <- Flirtual.Media.refresh_owner(user_id) do
      {:ok, images}
    end
  end

  defp on_profile?({:keep, id}, current_by_id), do: Map.has_key?(current_by_id, id)
  defp on_profile?(_, _), do: true

  defp parse(items) do
    items
    |> Enum.map(fn item ->
      case {item[:id], item[:original_file]} do
        {id, nil} when is_binary(id) -> {:keep, id}
        {nil, file} when is_binary(file) -> {:attach, item}
        _ -> :invalid
      end
    end)
    |> then(fn parsed ->
      if :invalid in parsed,
        do:
          {:error,
           Ash.Error.Action.InvalidArgument.exception(
             field: :images,
             message: "each image needs exactly one of id and original_file"
           )},
        else: {:ok, parsed}
    end)
  end

  defp place(items, current, options) do
    items
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {item, order}, {:ok, images} ->
      case place(item, order, current, options) do
        {:ok, image} -> {:cont, {:ok, [image | images]}}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
    |> case do
      {:ok, images} -> {:ok, Enum.reverse(images)}
      error -> error
    end
  end

  defp place({:keep, id}, order, current, options) do
    case Map.fetch!(current, id) do
      %Image{order: ^order} = image ->
        {:ok, image}

      image ->
        image |> Ash.Changeset.for_update(:reorder, %{order: order}, options) |> Ash.update()
    end
  end

  defp place({:attach, item}, order, _current, options) do
    Image
    |> Ash.Changeset.for_create(
      :attach,
      item
      |> Map.take([:original_file, :author_id, :author_name, :world_id, :world_name, :stereo])
      |> Map.put(:order, order),
      options
    )
    |> Ash.create()
  end

  defp remove([], _options), do: :ok

  defp remove(images, options) do
    images
    |> Ash.bulk_destroy(
      :destroy,
      %{},
      Keyword.merge(options,
        return_errors?: true,
        strategy: :stream,
        context: %{refresh_owner?: false}
      )
    )
    |> case do
      %Ash.BulkResult{status: :success} -> :ok
      %Ash.BulkResult{errors: errors} -> {:error, errors}
    end
  end
end
