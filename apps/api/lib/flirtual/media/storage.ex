defmodule Flirtual.Media.Storage do
  @moduledoc """
  Where an image's files live, and the bucket operations on them. Uploads land in the uploads
  bucket under their original key; processing writes variants to the content bucket under
  `external_id/<variant>` (`blur_id/blur`, `spatial_id/spatial`). Locally, with no R2 configured,
  both are files under `local_uploads_dir`, served by the API.

  Takes any map with an image's fields, so the Ash resource and the Ecto schema share it.
  """
  use Flirtual.Logger, :image_storage

  @not_found %{
    original_file: "e8212f93-af6f-4a2c-ac11-cb328bbc4aa4",
    external_id: "c40becbf-c934-433b-a680-2d475138b16e",
    blur_id: "3b872345-0743-4e1c-b4b6-3dfa4a757fc5"
  }

  @content_variants ~w(full profile thumb icon)

  @doc "The URL of an image's variant, or of the placeholder for a missing image."
  def url(image, variant \\ "full")

  def url(%{blur_id: blur_id}, "blur") when is_binary(blur_id),
    do: object_url(:content, blur_id <> "/blur")

  def url(%{spatial_id: spatial_id}, "spatial") when is_binary(spatial_id),
    do: object_url(:content, spatial_id <> "/spatial")

  def url(%{external_id: external_id}, variant) when is_binary(external_id),
    do: object_url(:content, external_id <> "/" <> variant)

  def url(%{original_file: original_file}, _) when is_binary(original_file),
    do: object_url(:uploads, original_file)

  def url(_, variant), do: url(@not_found, variant)

  @doc "The URL of a key in the `:content`, `:uploads` or `:retained` bucket."
  def object_url(bucket, key) when bucket in [:content, :uploads, :retained] and is_binary(key) do
    case Application.get_env(:flirtual, :"#{bucket}_origin") do
      nil -> local_file_url(key)
      origin -> origin |> URI.merge(URI.encode(key)) |> URI.to_string()
    end
  end

  defp local_file_url(key) do
    origin = Application.fetch_env!(:flirtual, :origin)
    "#{origin}/v1/images/files/#{URI.encode(key)}"
  end

  @max_fetch_size 10_000_000

  @doc "The bytes behind one of our own buckets' URLs; any other origin is refused."
  def fetch(url) when is_binary(url) do
    uri = URI.parse(url)

    trusted? =
      [:content_origin, :uploads_origin, :retained_origin]
      |> Enum.map(&Application.get_env(:flirtual, &1))
      |> Enum.any?(&(is_struct(&1, URI) and &1.scheme == uri.scheme and &1.host == uri.host))

    with true <- trusted?,
         {:ok, %Req.Response{status: 200, body: body}} when byte_size(body) <= @max_fetch_size <-
           Req.request(
             method: :get,
             url: url,
             decode_body: false,
             redirect: false,
             retry: false,
             receive_timeout: 15_000,
             finch: [name: Flirtual.Finch]
           ) do
      {:ok, body}
    else
      false -> {:error, :forbidden_origin}
      _ -> {:error, :not_found}
    end
  end

  @doc "An image's upload and every variant, as `{bucket, key}`."
  def objects(image) do
    uploads_keys = if is_binary(image.original_file), do: [image.original_file], else: []

    content_keys =
      if(is_binary(image.external_id),
        do: Enum.map(@content_variants, &"#{image.external_id}/#{&1}"),
        else: []
      ) ++
        if(is_binary(image.blur_id), do: ["#{image.blur_id}/blur"], else: []) ++
        if(is_binary(image.spatial_id), do: ["#{image.spatial_id}/spatial"], else: [])

    Enum.map(uploads_keys, &{bucket(:content_uploads), &1}) ++
      Enum.map(content_keys, &{bucket(:content), &1})
  end

  @doc "Deletes objects now; a missing one counts as deleted."
  # sobelow_skip ["Traversal.FileModule"]
  def delete_objects(objects) when is_list(objects) do
    if local?() do
      objects
      |> Enum.map(fn {_, key} -> File.rm(Path.join(local_dir(), key)) end)
      |> first_error()
    else
      objects
      |> Enum.map(fn {bucket, key} ->
        bucket |> ExAws.S3.delete_object(key) |> ExAws.request()
      end)
      |> first_error()
    end
  end

  @doc "Deletes objects in a job, retried on its own; for use inside a transaction."
  def queue_delete_objects([]), do: {:ok, nil}

  def queue_delete_objects(objects) when is_list(objects) do
    %{objects: Enum.map(objects, &Tuple.to_list/1)}
    |> Flirtual.ObanWorkers.DeleteImageObjects.new()
    |> Oban.insert()
  end

  @doc "The `{bucket, key}` behind a retained-copy URL."
  def retained_object(url) when is_binary(url) do
    origin = Application.get_env(:flirtual, :retained_origin)
    uri = URI.parse(url)

    if is_struct(origin, URI) and uri.scheme == origin.scheme and uri.host == origin.host and
         is_binary(uri.path),
       do: {bucket(:content_retained), uri.path |> String.trim_leading("/") |> URI.decode()}
  end

  def retained_object(_), do: nil

  @doc """
  Copies an image's upload into the retained bucket, for moderators to see after it's gone.
  The copy's URL, or nil locally or when the copy fails.
  """
  def retain(image, moderator_id) do
    if local?() do
      nil
    else
      case copy(image, bucket(:content_retained), moderator_id) do
        {:ok, id} -> object_url(:retained, id)
        :error -> nil
      end
    end
  end

  @doc "Copies an image's upload into quarantine, as the law requires for illegal content."
  def quarantine(image, moderator_id) do
    if local?(),
      do: {:ok, nil},
      else: copy(image, bucket(:content_quarantine), moderator_id)
  end

  defp copy(%{original_file: original_file} = image, bucket, moderator_id)
       when is_binary(original_file) do
    id = Ecto.UUID.generate()
    headers = source_headers(bucket(:content_uploads), original_file)

    bucket
    |> ExAws.S3.put_object_copy(id, bucket(:content_uploads), original_file,
      metadata_directive: "REPLACE",
      content_type: header(headers, "content-type"),
      cache_control: header(headers, "cache-control"),
      meta: inherited_meta(headers) ++ source_metadata(image, moderator_id)
    )
    |> ExAws.request()
    |> case do
      {:ok, _} -> {:ok, id}
      _ -> :error
    end
  end

  defp copy(_, _, _), do: :error

  defp source_metadata(image, moderator_id) do
    variant = fn id, name -> if id, do: object_url(:content, "#{id}/#{name}") end

    [
      {"source-url", object_url(:uploads, image.original_file)},
      {"url-full", variant.(image.external_id, "full")},
      {"url-profile", variant.(image.external_id, "profile")},
      {"url-thumb", variant.(image.external_id, "thumb")},
      {"url-icon", variant.(image.external_id, "icon")},
      {"url-blur", variant.(image.blur_id, "blur")},
      {"url-spatial", variant.(image.spatial_id, "spatial")},
      {"image-id", image.id},
      {"user-id", image.profile_id},
      {"moderator-id", moderator_id},
      {"phash", image.hash && to_string(image.hash)},
      {"retained-at", DateTime.utc_now() |> DateTime.to_iso8601()}
    ]
    |> Enum.filter(fn {_, value} -> is_binary(value) end)
  end

  defp source_headers(bucket, key) do
    case bucket |> ExAws.S3.head_object(key) |> ExAws.request() do
      {:ok, %{headers: headers}} ->
        Enum.map(headers, fn {name, value} -> {String.downcase(name), value} end)

      _ ->
        []
    end
  end

  defp header(headers, name),
    do: Enum.find_value(headers, fn {key, value} -> if key == name, do: value end)

  defp inherited_meta(headers),
    do: for({"x-amz-meta-" <> name, value} <- headers, do: {name, value})

  @doc "Stores a spatial (HEIC) rendition under `spatial_id/spatial`."
  # sobelow_skip ["Traversal.FileModule"]
  def put_spatial(spatial_id, body) when is_binary(spatial_id) and is_binary(body) do
    key = "#{spatial_id}/spatial"

    if local?() do
      path = Path.join(local_dir(), key)

      with :ok <- File.mkdir_p(Path.dirname(path)),
           :ok <- File.write(path, body),
           do: :ok,
           else: (_ -> :error)
    else
      bucket(:content)
      |> ExAws.S3.put_object(key, body,
        content_type: "image/heic",
        cache_control: "public, max-age=31536000, immutable"
      )
      |> ExAws.request()
      |> case do
        {:ok, _} -> :ok
        _ -> :error
      end
    end
  end

  @doc "Deletes every file of every image a user has."
  def delete_user_objects(images) when is_list(images) do
    with {:error, reason} <- images |> Enum.flat_map(&objects/1) |> delete_objects() do
      log(:error, [:delete_user_objects], reason)
      {:error, reason}
    end
  end

  def local?, do: Application.get_env(:flirtual, :local_uploads?) == true
  def local_dir, do: Application.fetch_env!(:flirtual, :local_uploads_dir)

  defp first_error(results), do: Enum.find(results, :ok, &(not deleted?(&1)))

  defp deleted?(:ok), do: true
  defp deleted?({:ok, _}), do: true
  defp deleted?({:error, :enoent}), do: true
  defp deleted?(_), do: false

  defp bucket(name), do: Application.fetch_env!(:flirtual, :buckets) |> Map.fetch!(name)
end
