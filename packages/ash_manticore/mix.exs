defmodule AshManticore.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/flirtual/ash_manticore"

  def project do
    [
      app: :ash_manticore,
      version: @version,
      elixir: "~> 1.15",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      hex: [cooldown: "3d"],
      deps: deps(),
      description: "An Ash data layer for Manticore Search, over its MySQL protocol.",
      package: package(),
      docs: docs(),
      source_url: @source_url
    ]
  end

  def application, do: [extra_applications: [:logger]]

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:ash, "~> 3.0"},
      {:ash_sql, "~> 0.8"},
      {:ecto_sql, "~> 3.13"},
      {:myxql, "~> 0.8"},
      {:ex_doc, "== 0.40.5", only: :dev, runtime: false}
    ]
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{"GitHub" => @source_url, "Changelog" => "#{@source_url}/blob/main/CHANGELOG.md"},
      files: ~w(lib .formatter.exs mix.exs README.md CHANGELOG.md LICENSE)
    ]
  end

  defp docs do
    [
      main: "readme",
      source_ref: "v#{@version}",
      extras: ["README.md", "CHANGELOG.md", "LICENSE"]
    ]
  end
end
