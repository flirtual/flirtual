defmodule Flirtual.Support.Article do
  @moduledoc "A published knowledge base article, as `Flirtual.Support.Articles` holds it."
  use Ash.Resource,
    domain: Flirtual.Support,
    data_layer: Ash.DataLayer.Simple,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.Support.{Article, Articles}

  rest do
    type "support_article"
  end

  actions do
    read :read do
      primary? true
      manual Article.Read
    end

    action :search, {:array, Article.Summary} do
      description "The articles matching `query`, best first; the most read without one."
      argument :query, :string

      run fn input, _context ->
        with :ok <- Article.Read.available() do
          articles =
            case input.arguments[:query] do
              query when is_binary(query) and query != "" -> Articles.search(query)
              _ -> Articles.popular()
            end

          {:ok, Enum.map(articles, &struct(Article.Summary, Articles.summary(&1)))}
        end
      end
    end
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end

  attributes do
    attribute :id, :integer, primary_key?: true, allow_nil?: false, public?: true
    attribute :title, :string, allow_nil?: false, public?: true
    attribute :body, :string, allow_nil?: false, public?: true, description: "HTML."
  end
end
