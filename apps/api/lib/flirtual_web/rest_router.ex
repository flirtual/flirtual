defmodule FlirtualWeb.RestRouter do
  @moduledoc "Serves `Flirtual.Accounts` as plain-JSON REST, with its OpenAPI document."
  use AshRest.Router,
    otp_app: :flirtual,
    domains: [Flirtual.Accounts, Flirtual.Profiles],
    open_api: "/open_api",
    title: "Flirtual"
end
