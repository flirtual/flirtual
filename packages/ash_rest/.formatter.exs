spark_locals_without_parens = [
  base_route: 2,
  base_route: 3,
  cache_control: 1,
  delete: 1,
  delete: 2,
  description: 1,
  get: 1,
  get: 2,
  include: 1,
  includes: 1,
  index: 1,
  index: 2,
  load: 1,
  on_success: 1,
  operation_id: 1,
  param: 1,
  patch: 1,
  patch: 2,
  post: 1,
  post: 2,
  put: 1,
  put: 2,
  read_action: 1,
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
