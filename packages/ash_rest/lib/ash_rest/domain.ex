defmodule AshRest.Domain do
  @route_schema [
    action: [
      type: :atom,
      required: true,
      doc: "The read action that answers the route."
    ],
    route: [
      type: :string,
      doc:
        "The path under the base route. Its `:params` are the action's arguments, or else fields the record must match."
    ],
    include: [
      type: {:list, {:or, [:atom, {:tuple, [:atom, :any]}]}},
      default: [],
      doc:
        "Relationships always included, as a tree like the resource's `includes`. A request's `?include=` adds to them."
    ],
    description: [
      type: :string,
      doc: "What the route answers, for the OpenAPI document."
    ]
  ]

  @get %Spark.Dsl.Entity{
    name: :get,
    target: AshRest.Route,
    auto_set_fields: [type: :get],
    describe:
      "Answers with one record, or 404 when there is none the actor may read. The default route is `/:id`.",
    examples: ["get :read", ~s(get :by_user, route: "/:user_id")],
    args: [:action],
    schema: @route_schema
  }

  @index %Spark.Dsl.Entity{
    name: :index,
    target: AshRest.Route,
    auto_set_fields: [type: :index],
    describe:
      "Answers with every record the actor may read, as a list. With a paginated action, `?limit=` and `?offset=` page it, and the answer is `{results, has_more}`. The default route is `/`.",
    examples: ["index :read"],
    args: [:action],
    schema: @route_schema
  }

  @base_route %Spark.Dsl.Entity{
    name: :base_route,
    target: AshRest.BaseRoute,
    describe: "A path prefix and the resource its routes read.",
    examples: [
      """
      base_route "/users", MyApp.User do
        get :read
        index :read
      end
      """
    ],
    args: [:route, :resource],
    schema: [
      route: [type: :string, required: true, doc: "The path prefix."],
      resource: [
        type: {:spark, Ash.Resource},
        required: true,
        doc: "The resource the contained routes read."
      ]
    ],
    entities: [routes: [@get, @index]]
  }

  @rest %Spark.Dsl.Section{
    name: :rest,
    describe: "The domain's REST routes, served by `AshRest.Router`.",
    examples: [
      """
      rest do
        routes do
          base_route "/users", MyApp.User do
            get :read
          end
        end
      end
      """
    ],
    sections: [
      %Spark.Dsl.Section{
        name: :routes,
        describe: "The routes, grouped by path prefix.",
        entities: [@base_route]
      }
    ]
  }

  @moduledoc "Declares the REST routes `AshRest.Router` serves for a domain."

  use Spark.Dsl.Extension,
    sections: [@rest],
    verifiers: [AshRest.Domain.Verifiers.VerifyRoutes],
    persisters: [AshRest.Domain.Persisters.DefineRouter]
end
