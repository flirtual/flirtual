defmodule FlirtualWeb.AshJsonApiRouter do
  # `FlirtualWeb.OpenApi` serves the OpenAPI document.
  use AshJsonApi.Router, domains: [Flirtual.Accounts]
end
