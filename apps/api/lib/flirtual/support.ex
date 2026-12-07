defmodule Flirtual.Support do
  @moduledoc """
  Help, through Freshdesk: the knowledge base's articles, and tickets filed from the app. Both
  answer not found while Freshdesk isn't configured.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain]

  alias Flirtual.Freshdesk
  alias Flirtual.Support.{Article, Articles, Ticket}

  rest do
    routes do
      base_route "/support/articles", Article do
        param :article_id

        get :search, route: "/", operation_id: "searchSupportArticles"
        get :read, operation_id: "getSupportArticle"
      end

      base_route "/support/tickets", Ticket do
        post :create, route: "/", operation_id: "createSupportTicket"
      end
    end
  end

  resources do
    resource Article
    resource Ticket
  end

  def available?, do: Freshdesk.configured?()

  def knowledge_base?, do: Articles.loaded?()
end
