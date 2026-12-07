defmodule Flirtual.Catalog.Config do
  @moduledoc "What this server offers, and where the request comes from."
  use Ash.Resource,
    domain: Flirtual.Catalog,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.Catalog.Config.Info

  actions do
    action :get, Info do
      description "What this server offers, and where the request comes from."

      run fn _input, context ->
        {:ok,
         %Info{
           country: context.source_context[:country],
           login_providers: Flirtual.Accounts.Login.providers(),
           support: Flirtual.Support.available?(),
           knowledge_base: Flirtual.Support.knowledge_base?(),
           data_version: Flirtual.Data.version(),
           user_count: Flirtual.Catalog.Config.UserCount.get()
         }}
      end
    end
  end

  policies do
    policy action(:get) do
      authorize_if always()
    end
  end
end
