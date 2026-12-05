defmodule Flirtual.Media.Image.Preparations.MatchHashes do
  @moduledoc """
  Limits a read to images on a profile within the search distance of some hashes, closest
  first: the `hashes` argument (`from: :hashes`), or the hash of the image the `image_id`
  argument names, which itself is left out (`from: :image`). An image without a hash matches
  nothing.
  """
  use Ash.Resource.Preparation

  require Ash.Query

  alias Flirtual.Media.{Classification, Image}

  @impl true
  def prepare(query, options, _context) do
    Ash.Query.before_action(query, fn query ->
      case hashes(query, options[:from]) do
        [] ->
          Ash.Query.filter(query, false)

        hashes ->
          query
          |> Ash.Query.filter(
            not is_nil(profile_id) and
              distance(hashes: ^hashes) <= ^Classification.search_threshold()
          )
          |> exclude(query.arguments[:image_id])
          |> Ash.Query.sort([{:distance, {%{hashes: hashes}, :asc}}, created_at: :desc])
      end
    end)
  end

  defp hashes(query, :hashes), do: query.arguments.hashes

  defp hashes(query, :image) do
    case Ash.get(Image, query.arguments.image_id, authorize?: false, not_found_error?: false) do
      {:ok, %Image{hash: hash}} when is_integer(hash) -> [hash]
      _ -> []
    end
  end

  defp exclude(query, nil), do: query
  defp exclude(query, image_id), do: Ash.Query.filter(query, id != ^image_id)
end
