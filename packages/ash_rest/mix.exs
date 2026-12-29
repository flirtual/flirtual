defmodule AshRest.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/flirtual/ash_rest"

  def project do
    [
      app: :ash_rest,
      version: @version,
      elixir: "~> 1.17",
      description: "A plain-JSON REST extension for the Ash Framework.",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      consolidate_protocols: Mix.env() == :prod,
      hex: [cooldown: "3d"],
      deps: deps(),
      docs: &docs/0,
      aliases: aliases(),
      package: package(),
      source_url: @source_url,
      homepage_url: @source_url
    ]
  end

  def application, do: [extra_applications: [:logger]]

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:ash, "~> 3.27"},
      {:spark, "~> 2.0"},
      {:plug, "~> 1.14"},
      {:jason, "~> 1.4"},
      {:telemetry, "~> 1.1"},
      {:picosat_elixir, "== 0.2.3", only: :test},
      {:sourceror, "== 1.13.2", only: [:dev, :test]},
      {:ex_doc, "== 0.40.5", only: :dev, runtime: false},
      {:igniter, "== 0.9.0", only: [:dev, :test]},
      {:credo, "== 1.7.19", only: [:dev, :test], runtime: false}
    ]
  end

  defp package do
    [
      licenses: ["MIT"],
      files:
        ~w(lib .formatter.exs mix.exs README.md CHANGELOG.md LICENSE documentation usage-rules.md),
      links: %{"GitHub" => @source_url, "Changelog" => "#{@source_url}/blob/main/CHANGELOG.md"}
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      extras: [
        {"README.md", title: "Home"},
        {"documentation/dsls/DSL-AshRest.Resource.md",
         search_data: Spark.Docs.search_data_for(AshRest.Resource)},
        {"documentation/dsls/DSL-AshRest.Domain.md",
         search_data: Spark.Docs.search_data_for(AshRest.Domain)},
        "CHANGELOG.md"
      ],
      groups_for_extras: [DSLs: ~r'documentation/dsls'],
      groups_for_modules: [
        AshRest: [AshRest, AshRest.Router, AshRest.Resource, AshRest.Domain],
        Introspection: [AshRest.Resource.Info, AshRest.Domain.Info, AshRest.Route],
        Errors: [AshRest.Error, AshRest.ToRestError],
        Utilities: [AshRest.OpenApi, AshRest.Audience],
        Internals: ~r/.*/
      ]
    ]
  end

  defp aliases do
    [
      credo: "credo --strict",
      docs: ["spark.cheat_sheets", "docs", "spark.replace_doc_links"],
      "spark.formatter": "spark.formatter --extensions AshRest.Resource,AshRest.Domain",
      "spark.cheat_sheets": "spark.cheat_sheets --extensions AshRest.Resource,AshRest.Domain"
    ]
  end
end
