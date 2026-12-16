defmodule Flirtual.Media.Pipeline do
  @moduledoc """
  The actor for the image pipeline's services: the upload worker reporting variants, signed in
  with the shared image access token (`IMAGE_ACCESS_TOKEN`) rather than a session. Policies
  admit it by name (`Flirtual.Checks.ImagePipeline`) and nowhere else.
  """
  defstruct []

  @doc "The pipeline actor, when `token` is the image access token."
  def authenticate(token) when is_binary(token) do
    expected = Application.fetch_env!(:flirtual, :image_access_token)
    if Plug.Crypto.secure_compare(token, expected), do: {:ok, %__MODULE__{}}, else: :error
  end
end
