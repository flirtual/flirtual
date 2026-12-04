defmodule FlirtualWeb.AshJsonApiRouter do
  use AshJsonApi.Router,
    domains: [Flirtual.Accounts],
    open_api: "/open_api"
end
