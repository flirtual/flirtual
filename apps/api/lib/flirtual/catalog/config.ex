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
           data_version: Flirtual.Data.version()
         }}
      end
    end

    action :count_users, :integer do
      description "How many accounts exist, for the landing page."
      allow_nil? false
      run fn _input, _context -> {:ok, Ash.count!(Flirtual.Accounts.User, authorize?: false)} end
    end
  end

  policies do
    policy action([:get, :count_users]) do
      authorize_if always()
    end
  end
end
