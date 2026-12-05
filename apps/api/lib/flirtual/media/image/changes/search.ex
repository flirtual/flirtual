defmodule Flirtual.Media.Image.Changes.Search do
  @moduledoc """
  The `:search` action: hashes the image given, as base64 `data` or one of our own URLs, then
  reads the images that match it.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Media.{Classification, Errors, Image, Storage}

  @max_size 10_000_000

  @impl true
  def run(input, _options, context) do
    with {:ok, bytes} <- bytes(input.arguments),
         {:ok, hashes} <- Classification.hash(bytes) do
      Image
      |> Ash.Query.for_read(:matching, %{hashes: hashes}, Ash.Context.to_opts(context))
      |> Ash.read()
    else
      {:error, reason} -> {:error, Errors.SearchFailed.exception(reason: reason)}
    end
  end

  defp bytes(%{data: data}) when is_binary(data) do
    case Base.decode64(data, ignore: :whitespace) do
      {:ok, bytes} when byte_size(bytes) in 1..@max_size -> {:ok, bytes}
      _ -> {:error, :invalid_data}
    end
  end

  defp bytes(%{url: url}) when is_binary(url), do: Storage.fetch(url)
  defp bytes(_), do: {:error, :no_image}
end
