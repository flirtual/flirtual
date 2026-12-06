defmodule FlirtualWeb.RestRouter do
  @moduledoc "Serves the Ash domains as plain-JSON REST, with their OpenAPI document."
  use AshRest.Router,
    otp_app: :flirtual,
    domains: [
      Flirtual.Accounts,
      Flirtual.Profiles,
      Flirtual.Media,
      Flirtual.Connections,
      Flirtual.Chat,
      Flirtual.Moderation,
      Flirtual.Billing,
      Flirtual.Matchmaking,
      Flirtual.Search,
      Flirtual.Catalog,
      Flirtual.Support,
      Flirtual.Stats
    ],
    open_api: "/open_api",
    title: "Flirtual",
    # The image search sends an upload of up to 10 MB as base64.
    max_body_length: 15_000_000
end
