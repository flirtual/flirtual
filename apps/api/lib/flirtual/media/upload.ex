defmodule Flirtual.Media.Upload do
  @moduledoc """
  Tokens for direct uploads. The API names the object key and signs a short-lived token for
  it; the tus server (`apps/tus-server`, or the API itself locally) accepts a write to that key
  only with the token.
  """

  @lifetime 3600
  @max_size 64_000_000

  # The namespace the tus server routes writes into; see apps/tus-server.
  @audience "attachments"

  def max_size, do: @max_size

  @doc "A new object key, where to send it, and the token that lets it be written."
  def new do
    id = Ecto.UUID.generate()
    %{id: id, upload_url: url(), upload_token: sign(id)}
  end

  @doc "Where uploads go: the tus server, or the API's stand-in locally."
  def url do
    if Flirtual.Media.Storage.local?(),
      do: "#{Application.fetch_env!(:flirtual, :origin)}/v1/images/uploads",
      else: Application.fetch_env!(:flirtual, :upload_url)
  end

  @doc "The object key a token lets its bearer write, if it is valid and unexpired."
  def verify(token) when is_binary(token) do
    with {:ok, %{"sub" => id, "aud" => @audience, "exp" => expires_at}} <-
           Joken.Signer.verify(token, signer()),
         true <- expires_at > System.os_time(:second),
         {:ok, _} <- Ecto.UUID.cast(id) do
      {:ok, id}
    else
      _ -> :error
    end
  end

  # The exact object key tus-server may write and how large that write may be.
  defp sign(id) do
    issued_at = System.os_time(:second)

    {:ok, token} =
      Joken.Signer.sign(
        %{
          "aud" => @audience,
          "sub" => id,
          "scope" => "write",
          "maxLen" => @max_size,
          "iat" => issued_at,
          "exp" => issued_at + @lifetime
        },
        signer()
      )

    token
  end

  defp signer do
    :flirtual
    |> Application.fetch_env!(:upload_secret)
    |> Base.decode64!()
    |> then(&Joken.Signer.create("HS256", &1))
  end
end
