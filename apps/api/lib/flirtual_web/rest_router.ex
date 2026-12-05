defmodule FlirtualWeb.RestRouter do
  @moduledoc "Serves the Ash domains as plain-JSON REST, with their OpenAPI document."
  use AshRest.Router,
    otp_app: :flirtual,
    domains: [Flirtual.Accounts, Flirtual.Profiles, Flirtual.Matchmaking, Flirtual.Search],
    open_api: "/open_api",
    title: "Flirtual"
end
