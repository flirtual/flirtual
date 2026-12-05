defmodule Flirtual.Media.Image.Changes.CreateUpload do
  @moduledoc "Signs an upload."
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Media.Upload

  @impl true
  def run(_input, _options, %{actor: %Flirtual.User{}}), do: {:ok, Upload.new()}
end
