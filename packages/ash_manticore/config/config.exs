import Config

config :ash, default_string_length_count: :codepoints

if config_env() == :test do
  config :ash_manticore, ecto_repos: [AshManticore.Test.Repo]

  config :ash_manticore, AshManticore.Test.Repo,
    hostname: System.get_env("MANTICORE_HOST", "localhost"),
    port: String.to_integer(System.get_env("MANTICORE_PORT", "9306")),
    username: "manticore",
    pool_size: 2

  config :logger, level: :warning
end
