spark_locals_without_parens = [
  base_route: 2,
  base_route: 3,
  description: 1,
  field_names: 1,
  get: 1,
  get: 2,
  include: 1,
  includes: 1,
  index: 1,
  index: 2,
  load: 1,
  route: 1,
  type: 1
]

[
  import_deps: [:ash, :spark],
  inputs: ["{mix,.formatter}.exs", "{lib,test}/**/*.{ex,exs}"],
  plugins: [Spark.Formatter],
  locals_without_parens: spark_locals_without_parens,
  export: [locals_without_parens: spark_locals_without_parens]
]
