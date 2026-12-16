[
  import_deps: [
    :ash_cloak,
    :ash_hooks,
    :ash_oban,
    :ash_rest,
    :ash_phoenix,
    :ash_postgres,
    :ash,
    :reactor,
    :ecto,
    :phoenix
  ],
  inputs: [
    "*.{ex,exs}",
    "priv/*/*seeds.exs",
    "{config,lib}/**/*.{ex,exs}",
    "../../packages/data/mix.exs",
    "../../packages/data/lib/**/*.ex"
  ],
  subdirectories: ["priv/*/migrations"],
  plugins: [Spark.Formatter]
]
