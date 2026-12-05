defmodule Flirtual.Support.Article.Read do
  @moduledoc "Reads articles from `Flirtual.Support.Articles`."
  use Ash.Resource.ManualRead

  alias Ash.Error.Query.NotFound
  alias Flirtual.Support
  alias Flirtual.Support.{Article, Articles}

  @impl true
  def read(query, _data_layer_query, _options, _context) do
    with :ok <- available() do
      Ash.Query.apply_to(query, Enum.map(Articles.all(), &struct(Article, Articles.detail(&1))))
    end
  end

  @doc "`:ok` while Freshdesk is configured; not found otherwise, as if there were no articles."
  def available do
    if Support.available?(),
      do: :ok,
      else: {:error, NotFound.exception(resource: Article)}
  end
end
