defmodule FlirtualWeb.ImageController do
  @moduledoc """
  Image files over plain HTTP: the redirect from an image to its variant's URL, and locally,
  where R2 isn't configured, a tus server for uploads and the files themselves. Everything
  else about images is `Flirtual.Media`, over AshRest.
  """
  use FlirtualWeb, :controller

  import FlirtualWeb.Utilities

  alias Flirtual.Media.{Image, Storage, Upload}

  action_fallback(FlirtualWeb.FallbackController)

  @max_upload_size Upload.max_size()

  defp local_uploads?, do: Storage.local?()

  defp authorized_upload_id(conn) do
    with ["Bearer " <> token] <- get_req_header(conn, "authorization"),
         {:ok, id} <- Upload.verify(token) do
      {:ok, id}
    else
      _ -> {:error, {:unauthorized, :invalid_upload_token}}
    end
  end

  # For local file uploads in dev, we stand in for the tus server. The offset is
  # however much of the partial file we've already written.
  @tus_version "1.0.0"

  def tus_options(conn, _params) do
    conn
    |> put_resp_header("tus-resumable", @tus_version)
    |> put_resp_header("tus-version", @tus_version)
    |> put_resp_header("tus-extension", "creation")
    |> put_resp_header("tus-max-size", to_string(@max_upload_size))
    |> send_resp(:no_content, "")
  end

  # sobelow_skip ["Traversal.FileModule"]
  def tus_create(conn, _params) do
    with true <- local_uploads?(),
         {:ok, id} <- authorized_upload_id(conn),
         [raw_length] <- get_req_header(conn, "upload-length"),
         {upload_length, ""} <- Integer.parse(raw_length),
         true <- upload_length > 0 and upload_length <= @max_upload_size do
      File.mkdir_p!(local_uploads_dir())
      File.write!(tus_length_path(id), raw_length)
      File.write!(tus_partial_path(id), "")

      conn
      |> put_resp_header("tus-resumable", @tus_version)
      |> put_resp_header("location", "#{Upload.url()}/#{id}")
      |> put_resp_header("upload-offset", "0")
      |> send_resp(:created, "")
    else
      false -> {:error, {:not_found}}
      {:error, error} -> {:error, error}
      _ -> {:error, {:bad_request, :invalid_upload_length}}
    end
  end

  def tus_head(conn, %{"image_id" => id}) do
    with true <- local_uploads?(),
         {:ok, ^id} <- authorized_upload_id(conn),
         {:ok, upload_length} <- tus_expected_length(id) do
      conn
      |> put_resp_header("tus-resumable", @tus_version)
      |> put_resp_header("cache-control", "no-store")
      |> put_resp_header("upload-offset", to_string(tus_offset(id)))
      |> put_resp_header("upload-length", to_string(upload_length))
      |> send_resp(:ok, "")
    else
      _ -> {:error, {:not_found, :upload_not_found}}
    end
  end

  # sobelow_skip ["Traversal.FileModule"]
  def tus_patch(conn, %{"image_id" => id}) do
    with true <- local_uploads?(),
         {:ok, ^id} <- authorized_upload_id(conn),
         ["application/offset+octet-stream"] <- get_req_header(conn, "content-type"),
         {:ok, upload_length} <- tus_expected_length(id),
         offset = tus_offset(id),
         [^offset] <- conn |> get_req_header("upload-offset") |> Enum.map(&String.to_integer/1),
         {:ok, body, conn} <- read_body(conn, length: @max_upload_size) do
      File.write!(tus_partial_path(id), body, [:append])
      next = offset + byte_size(body)

      if next >= upload_length do
        File.rename!(tus_partial_path(id), Path.join(local_uploads_dir(), id))
        File.rm(tus_length_path(id))
      end

      conn
      |> put_resp_header("tus-resumable", @tus_version)
      |> put_resp_header("upload-offset", to_string(next))
      |> send_resp(:no_content, "")
    else
      _ -> {:error, {:conflict, :upload_offset_mismatch}}
    end
  end

  defp local_uploads_dir, do: Storage.local_dir()

  defp tus_partial_path(id), do: Path.join(local_uploads_dir(), "#{id}.part")
  defp tus_length_path(id), do: Path.join(local_uploads_dir(), "#{id}.length")

  defp tus_offset(id) do
    case File.stat(tus_partial_path(id)) do
      {:ok, %File.Stat{size: size}} -> size
      _ -> 0
    end
  end

  # sobelow_skip ["Traversal.FileModule"]
  defp tus_expected_length(id) do
    with {:ok, contents} <- File.read(tus_length_path(id)),
         {upload_length, ""} <- Integer.parse(contents) do
      {:ok, upload_length}
    else
      _ -> :error
    end
  end

  # sobelow_skip ["Traversal.SendFile"]
  def local_file(conn, %{"path" => [_ | _] = path_parts}) do
    with true <- local_uploads?(),
         uploads_dir = local_uploads_dir(),
         {:ok, relative} <- Path.safe_relative(Path.join(path_parts), uploads_dir),
         file_path = Path.join(uploads_dir, relative),
         true <- File.exists?(file_path) do
      conn
      |> cache_control([:public, :immutable, {"max-age", [year: 1]}])
      |> send_file(200, file_path)
    else
      _ -> {:error, {:not_found, :file_not_found}}
    end
  end

  def view(conn, %{"image_id" => image_id, "type" => variant}) do
    case Ash.get(Image, image_id, authorize?: false, not_found_error?: false) do
      {:ok, %Image{} = image} ->
        conn =
          conn
          |> cache_control([:public, :immutable, {"max-age", [year: 1]}])
          |> then(
            &if(image.external_id, do: put_resp_header(&1, "etag", image.external_id), else: &1)
          )

        conn
        |> put_status(:permanent_redirect)
        |> redirect(external: Storage.url(image, variant))

      _ ->
        redirect(conn, external: Storage.url(nil))
    end
  end

  def view(conn, %{"image_id" => image_id}),
    do: view(conn, %{"image_id" => image_id, "type" => "full"})
end
