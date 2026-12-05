defmodule Flirtual.Media.Image.Changes.CreateUpload do
  @moduledoc "Signs an upload, at most 100 per user in twelve hours."
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Media.{Errors, Upload}

  @twelve_hours 43_200_000
  @limit 100

  @impl true
  def run(_input, _options, %{actor: %Flirtual.User{id: user_id}}) do
    case ExRated.check_rate("upload_image:#{user_id}", @twelve_hours, @limit) do
      {:ok, _} -> {:ok, Upload.new()}
      {:error, _} -> {:error, Errors.UploadRateLimited.exception([])}
    end
  end
end
