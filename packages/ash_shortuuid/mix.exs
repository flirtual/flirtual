defmodule AshShortUUID.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/flirtual/flirtual"

  def project do
    [
      app: :ash_shortuuid,
      version: @version,
      elixir: "~> 1.17",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      hex: [cooldown: "3d"],
      deps: deps(),
      description: "An Ash type for UUIDs exposed as ShortUUID strings.",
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
      {:ash, ash_version("~> 3.25")},
      {:ecto, "~> 3.10"},
      {:shortuuid, "~> 4.1"},
      {:ex_doc, "== 0.40.5", only: :dev, runtime: false}
    ]
  end

  defp ash_version(default) do
    case System.get_env("ASH_VERSION") do
      nil -> default
      version -> "== #{version}"
    end
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{
        "GitHub" => "#{@source_url}/tree/main/packages/ash_shortuuid",
        "Changelog" => "#{@source_url}/blob/main/packages/ash_shortuuid/CHANGELOG.md"
      },
      files: ~w(lib .formatter.exs mix.exs README.md CHANGELOG.md LICENSE)
    ]
  end

  defp docs do
    [
      main: "readme",
      source_url_pattern:
        "#{@source_url}/blob/ash_shortuuid-v#{@version}/packages/ash_shortuuid/%{path}#L%{line}",
      extras: ["README.md", "CHANGELOG.md", "LICENSE"]
    ]
  end
end
