defmodule Flirtual.MixProject do
  use Mix.Project

  def project do
    [
      app: :flirtual,
      version: "0.1.0",
      elixir: "~> 1.20",
      hex: [
        cooldown: "3d",
        # Cloak's AES-CTR ciphers, which `Flirtual.Vault` never configures: it uses only AES-GCM,
        # the advisory's own workaround (https://osv.dev/vulnerability/EEF-CVE-2026-95105).
        ignore_advisories: ["EEF-CVE-2026-95105"]
      ],
      elixirc_paths: elixirc_paths(Mix.env()),
      compilers: [:ash_signals] ++ Mix.compilers(),
      start_permanent: Mix.env() == :prod,
      listeners: [Phoenix.CodeReloader],
      aliases: aliases(),
      deps: deps(),
      consolidate_protocols: Mix.env() != :dev,
      usage_rules: usage_rules()
    ]
  end

  # Agent skills built from the usage rules our dependencies ship: `mix usage_rules.sync`.
  defp usage_rules do
    [
      skills: [
        location: ".claude/skills",
        build: [
          "ash-framework": [
            description:
              "Load before writing or changing any module that uses Ash.Resource, Ash.Domain, AshPostgres, AshRest or AshPhoenix, or when debugging Ash.Error.Forbidden or a policy breakdown.",
            usage_rules: [:ash, ~r/^ash_/, :spark, :reactor]
          ]
        ]
      ]
    ]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [
      mod: {Flirtual.Application, []},
      extra_applications: [:logger, :runtime_tools, :ecto_sql, :os_mon]
    ]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      {:sourceror, "~> 1.8", only: [:dev, :test]},
      {:open_api_spex, "~> 3.0"},
      # 5.0 for its WebAuthn and OTP strategies; an exact pin, as release candidates break.
      {:ash_authentication, "== 5.0.0-rc.21"},
      {:ash_cloak, "~> 0.5.0"},
      {:cloak, "~> 1.1"},
      {:ash_oban, "~> 0.10.3"},
      {:ash_state_machine, "~> 0.3.1"},
      {:ash_hooks, "~> 3.18"},
      {:ash_phoenix, "~> 2.0"},
      {:ash_postgres, "~> 2.0"},
      # 3.39 fixes forbid_if checks decided against records (EEF-CVE-2026-126333) and
      # policies skipped by aggregates and atomic writes (EEF-CVE-2026-140867, -137159, -135701).
      {:ash, "~> 3.39"},
      {:picosat_elixir, "~> 0.2"},
      # ash_authentication still asks for argon2_elixir 4.x and bcrypt_elixir 3.x; drop the
      # overrides once team-alembic/ash_authentication#1270 is released.
      {:argon2_elixir, "~> 5.0", override: true},
      {:bcrypt_elixir, "~> 4.0", override: true},
      {:phoenix, "~> 1.8.0"},
      {:phoenix_view, "~> 2.0"},
      {:phoenix_live_dashboard, "~> 0.9.0"},
      {:ecto_psql_extras, "~> 0.8.8"},
      {:phoenix_ecto, "~> 4.4"},
      {:cors_plug, "~> 3.0"},
      {:shortuuid, "~> 4.3"},
      {:ecto_network, "~> 1.6"},
      {:ecto_sql, "~> 3.10"},
      {:postgrex, ">= 0.0.0"},
      {:oban, "~> 2.16"},
      {:oban_web, "~> 2.12"},
      {:tz, "~> 0.28.1"},
      {:tz_extra, "~> 0.45.0"},
      {:distance, "~> 1.1"},
      {:ex_rated, "~> 2.1"},
      {:ash_rate_limiter, "~> 2.0"},
      {:fly_postgres, "~> 0.3.4"},
      {:myxql, "~> 0.9.0"},
      {:ex_aws, "~> 2.5"},
      {:ex_phone_number, "~> 0.4.12"},
      {:ex_aws_s3, "~> 2.5"},
      {:chargebeex, "~> 0.10.0"},
      {:phoenix_html, "~> 4.1"},
      {:faker, "~> 0.19.0"},
      {:recase, "~> 0.9.0"},
      {:swoosh, "~> 1.3"},
      {:gen_smtp, "~> 1.2"},
      {:goth, "~> 1.4"},
      {:pigeon, "~> 2.0"},
      {:wax_, "~> 0.7.0"},
      {:httpoison, "~> 3.0", override: true},
      {:tls_certificate_check, "~> 1.20"},
      {:finch, "~> 0.25.0"},
      {:req, "~> 0.7.0"},
      {:req_llm, "~> 1.17"},
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      {:opentelemetry, "~> 1.7"},
      {:opentelemetry_api, "~> 1.5"},
      {:opentelemetry_exporter, "~> 1.10"},
      {:opentelemetry_semantic_conventions, "~> 1.27"},
      {:opentelemetry_phoenix, "~> 2.0"},
      {:opentelemetry_bandit, "~> 0.3.0"},
      {:opentelemetry_ecto, "~> 1.2"},
      {:opentelemetry_oban, "~> 1.2"},
      # 0.2.0 crashes on Req 0.7's stream results; the fix is unreleased:
      # https://github.com/open-telemetry/opentelemetry-erlang-contrib/commit/7f48f84
      {:opentelemetry_finch,
       github: "open-telemetry/opentelemetry-erlang-contrib",
       ref: "0631e00b739e8c493891f4af87027ac444e129dd",
       sparse: "instrumentation/opentelemetry_finch"},
      {:jason, "~> 1.4"},
      {:gettext, "~> 1.1.0"},
      {:flirtual_data, path: "../../packages/data"},
      {:ash_rest, path: "../../packages/ash_rest"},
      {:ash_manticore, path: "../../packages/ash_manticore"},
      {:ash_shortuuid, path: "../../packages/ash_shortuuid"},
      {:ex_cldr_collation, "~> 1.1"},
      {:ex_cldr_messages, "~> 2.0"},
      {:joken, "~> 2.5"},
      {:sentry, "~> 14.0"},
      {:bandit, "~> 1.6"},
      {:libcluster, "~> 3.3"},
      {:floki, "~> 0.38.0"},
      {:fast_html, "~> 2.0"},
      {:ex_check, "== 0.17.1", only: [:dev], runtime: false},
      {:credo, "== 1.7.19", only: [:dev, :test], runtime: false},
      {:ash_credo, "== 0.19.2", only: [:dev, :test], runtime: false},
      {:mix_audit, "== 2.1.5", only: [:dev, :test], runtime: false},
      {:sobelow, "== 0.19.0", only: [:dev, :test], runtime: false},
      {:tidewave, "== 0.9.2", only: :dev},
      {:igniter, "== 0.9.0", only: [:dev, :test]},
      {:usage_rules, "== 1.3.1", only: :dev},
      {:kadabra, "~> 0.6.3"},
      {:vrchat, "~> 1.20.0"}
    ]
  end

  # Aliases are shortcuts or tasks specific to the current project.
  # For example, to install project dependencies and perform other setup tasks, run:
  #
  #     $ mix setup
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      setup: ["deps.get", "ecto.setup"],
      "deps.get": ["deps.get", &sync_agent_skills/1],
      "ecto.setup": ["ecto.create", "ecto.migrate"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ash.setup --quiet", "test"],
      open_api:
        "ash_rest.open_api FlirtualWeb.RestRouter --output priv/open_api.json --prefix /v2"
    ]
  end

  # The skills usage_rules builds are kept out of git, so each dev install builds them afresh.
  defp sync_agent_skills(_args) do
    if Mix.env() == :dev, do: Mix.Task.run("usage_rules.sync", ["--yes"])
  end
end
