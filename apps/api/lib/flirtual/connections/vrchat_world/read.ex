defmodule Flirtual.Connections.VRChatWorld.Read do
  @moduledoc "Fetches a page of worlds from VRChat: a category's, or a search's."
  use Ash.Resource.ManualRead

  alias Flirtual.Errors.Failed
  alias Flirtual.Features
  alias Flirtual.Connections.VRChatWorld

  @impl true
  def read(query, _data_layer_query, _options, _context) do
    per_page = VRChatWorld.per_page()
    page = [n: per_page, offset: (Ash.Query.get_argument(query, :page) || 0) * per_page]

    case {Features.vrchat?(), Ash.Query.get_argument(query, :category),
          Ash.Query.get_argument(query, :search)} do
      {false, _category, _search} ->
        {:error, Ash.Error.Query.NotFound.exception(resource: VRChatWorld)}

      {true, category, nil} when not is_nil(category) ->
        fetch(query, &Flirtual.VRChat.get_worlds_by_category(&1, Atom.to_string(category), page))

      {true, nil, search} when not is_nil(search) ->
        fetch(query, &VRChat.Worlds.search_worlds(&1, page ++ search_options(search)))

      {true, _category, _search} ->
        {:error,
         Ash.Error.Query.InvalidArgument.exception(
           field: :category,
           message: "give a category or a search, not both or neither"
         )}
    end
  end

  defp search_options(search),
    do: [search: search, featured: false, sort: "relevance", fuzzy: true, order: "descending"]

  defp fetch(query, request) do
    case Flirtual.VRChat.with_session(request) do
      {:ok, worlds} ->
        Ash.Query.apply_to(query, Enum.map(worlds, &world/1))

      {:error, %{status: 429}} ->
        {:error, AshRateLimiter.LimitExceeded.exception([])}

      {:error, :not_configured} ->
        {:error, Failed.exception(status: 503, code: :vrchat_unavailable)}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp world(world) do
    %VRChatWorld{
      id: world.id,
      name: world.name,
      description: Flirtual.VRChat.unescape(Map.get(world, :description, "")),
      tags: world.tags,
      author_id: world.authorId,
      author_name: world.authorName,
      image_url: world.imageUrl,
      thumbnail_image_url: world.thumbnailImageUrl
    }
  end
end
