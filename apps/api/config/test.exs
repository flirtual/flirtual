import Config

config :ash,
  policies: [show_policy_breakdowns?: true],
  keyset_signing_secret: "SF/Kthj7ESYen0GCuzCz20ZuKI5C85gYreHTvB1O2Hs",
  disable_async?: true

# Only in tests, remove the complexity from the password hashing algorithm
config :bcrypt_elixir, :log_rounds, 1
config :argon2_elixir, t_cost: 1, m_cost: 8

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :flirtual, Flirtual.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  database: "flirtual_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: 10

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :flirtual, FlirtualWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "qSuvZaUX+Ee+Kz2HLGE8XMsQikWf2uYBENL06Dtb93pis6eTRJBogpw3Ebr7s6l3",
  server: false

# Tests empty and rebuild the search table, so never the one a dev server on the same Manticore
# uses.
config :flirtual, Flirtual.Search, table: "profiles_test#{System.get_env("MIX_TEST_PARTITION")}"

# In tests we don't run Oban jobs
config :flirtual, Oban, testing: :inline

# Chargebee and RevenueCat answer from `Req.Test` stubs, never for real.
config :flirtual, :billing_req_options, plug: {Req.Test, Flirtual.Billing}

# Turnstile answers from a `Req.Test` stub, never Cloudflare.
config :flirtual, :turnstile_req_options, plug: {Req.Test, Flirtual.Turnstile}

# Freshdesk and Discord too, for the tests that configure them.
config :flirtual, :freshdesk_req_options, plug: {Req.Test, Flirtual.Freshdesk}
config :flirtual, :discord_req_options, plug: {Req.Test, Flirtual.Discord}

# Tests rank on demand, inside their sandbox.
config :flirtual, Flirtual.Popularity, refresh: false

# In test we don't send emails.
config :flirtual, Flirtual.Mailer, adapter: Swoosh.Adapters.Test
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warn

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime
