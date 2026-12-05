defmodule AshRest.MixProject do
  use Mix.Project

  def project do
    [
      app: :ash_rest,
      version: "0.1.0",
      elixir: "~> 1.20",
      elixirc_paths: elixirc_paths(Mix.env()),
      # Shares the API's dependencies and lockfile, so testing this package fetches nothing
      # the API hasn't already pinned.
      deps_path: "../../apps/api/deps",
      lockfile: "../../apps/api/mix.lock",
      hex: [cooldown: "3d"],
      deps: deps()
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
      {:picosat_elixir, "~> 0.2", only: :test},
      {:sourceror, "~> 1.8", only: [:dev, :test]}
    ]
  end
end
