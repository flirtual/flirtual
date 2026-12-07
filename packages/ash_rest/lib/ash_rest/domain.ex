defmodule AshRest.Domain do
  @route_schema [
    action: [
      type: :atom,
      required: true,
      doc: "The action that answers the route."
    ],
    operation_id: [
      type: :string,
      doc:
        "The route's OpenAPI `operationId`, which generated clients name their function after. Defaults to the verb and resource type, as `getUser`, `listPost` or `updateProfile`; see `AshRest.Route.operation_id/1`."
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

  # Only reads answer with a body a cache may keep.
  @read_route_schema @route_schema ++
                       [
                         cache_control: [
                           type: {:or, [:string, :mfa]},
                           doc:
                             "The `Cache-Control` a successful answer carries, in place of `private`: a value, or `{module, function, args}` called with the action's query or input, then `args`, returning one."
                         ]
                       ]

  # A write may answer with more than its body, such as the session a sign-in starts.
  @write_route_schema @route_schema ++
                        [
                          answer: [
                            type: {:or, [:atom, {:list, :atom}]},
                            doc:
                              "What a create or update answers with in place of the whole record: a relationship's name, for its records as written, or a list of the record's fields. For a route that changes one part of a record, so it answers with that part."
                          ],
                          body: [
                            type: :atom,
                            doc:
                              "The one input the whole request body is, such as a list or map, in place of a JSON object naming each input. For a route whose body would otherwise only repeat the route, as `PUT /profiles/:id/images` with `{\"images\": [...]}`."
                          ],
                          on_success: [
                            type: :mfa,
                            doc:
                              "`{module, function, args}` called with the `Plug.Conn`, what the action returned (`nil` for nothing), then `args`, once it succeeds and before the answer is rendered. Returns the conn to answer on, so it can set what a body can't carry, such as a session cookie; a generic action's answer is loaded for that conn's actor, so a sign-in can answer as the user it signed in."
                          ]
                        ]

  # A patch or delete runs its update or destroy on a record it finds first.
  @finding_route_schema @write_route_schema ++
                          [
                            read_action: [
                              type: :atom,
                              doc:
                                "The read that finds the record an update or destroy runs on, in place of the primary read. Path params that are its arguments are passed to it; the rest are fields the record must match."
                            ]
                          ]

  @get %Spark.Dsl.Entity{
    name: :get,
    target: AshRest.Route,
    auto_set_fields: [type: :get],
    describe:
      "Answers with one record, or 404 when there is none the actor may read; or with what a generic action returns, given its inputs as query and path params. The default route is `/:id`.",
    examples: ["get :read", ~s(get :by_user, route: "/:user_id")],
    args: [:action],
    schema: @read_route_schema
  }

  @index %Spark.Dsl.Entity{
    name: :index,
    target: AshRest.Route,
    auto_set_fields: [type: :index],
    describe:
      "Answers with every record the actor may read, as a list. With a paginated action, `?limit=` and `?offset=` page it, and the answer is `{results, has_more}`. The default route is `/`.",
    examples: ["index :read"],
    args: [:action],
    schema: @read_route_schema
  }

  @post %Spark.Dsl.Entity{
    name: :post,
    target: AshRest.Route,
    auto_set_fields: [type: :post],
    describe:
      "Runs a create action, answering 201 with the record; an update action, as `patch` does, for a write that adds to what the record holds; or a generic action, answering 200 with what it returns (204 when it returns nothing). The JSON body holds the action's inputs; path params are arguments, or name the record an update runs on. The default route is `/`.",
    examples: [
      "post :create",
      ~s(post :respond, route: "/:id/respond"),
      ~s(post :add_push_token, route: "/:id/push-tokens")
    ],
    args: [:action],
    schema: @finding_route_schema
  }

  @patch %Spark.Dsl.Entity{
    name: :patch,
    target: AshRest.Route,
    auto_set_fields: [type: :patch],
    describe:
      "Runs an update action on the record the path names, answering with it updated, or 404 when there is none the actor may read; or a generic action, answering 200 with what it returns (204 when it returns nothing). The JSON body holds the action's inputs; a generic action takes its path params as arguments. The default route is `/:id`.",
    examples: [
      "patch :update",
      ~s(patch :dismiss, route: "/:kind/notice"),
      "patch :update, read_action: :by_reference"
    ],
    args: [:action],
    schema: @finding_route_schema
  }

  @put %Spark.Dsl.Entity{
    name: :put,
    target: AshRest.Route,
    auto_set_fields: [type: :put],
    describe:
      "Runs an update or generic action as `patch` does, for a write that sets something whole, so sending it again changes nothing more: a list replaced, a state turned on. The default route is `/:id`.",
    examples: [~s(put :set_tags, route: "/:id/tags"), ~s(put :block, route: "/:target_id/block")],
    args: [:action],
    schema: @finding_route_schema
  }

  @delete %Spark.Dsl.Entity{
    name: :delete,
    target: AshRest.Route,
    auto_set_fields: [type: :delete],
    describe:
      "Runs a destroy action on the record the path names, answering 204, or 404 when there is none the actor may read; or an update or generic action, as `patch` does, for a write that takes something away. Inputs the path doesn't hold come from a JSON body, as for `patch`. The default route is `/:id`.",
    examples: ["delete :destroy", ~s(delete :unblock, route: "/:target_id")],
    args: [:action],
    schema: @finding_route_schema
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
      """,
      """
      base_route "/reports", MyApp.Report do
        param :report_id
        get :read
        patch :review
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
      ],
      param: [
        type: :atom,
        default: :id,
        doc:
          "The path param that names a record by its primary key, as Phoenix's `resources` takes `param`: with `param: :report_id`, `/:report_id` finds the report whose `id` it holds. A route whose action, or the read that finds its record, takes an argument of that name passes it there instead. Routes that name no path default to `/:param`."
      ]
    ],
    entities: [routes: [@get, @index, @post, @patch, @put, @delete]]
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
