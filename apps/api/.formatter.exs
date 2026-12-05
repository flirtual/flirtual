[
  import_deps: [
    :ash_graphql,
    :absinthe,
    :ash_json_api,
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
  plugins: [Absinthe.Formatter, Spark.Formatter]
]
