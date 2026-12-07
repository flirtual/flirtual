# AshRest

Plain-JSON REST for [Ash](https://hexdocs.pm/ash) resources, beside
[AshJsonApi](https://hexdocs.pm/ash_json_api) and [AshGraphql](https://hexdocs.pm/ash_graphql).

AshJsonApi speaks the JSON:API spec: records wrapped in `data`, `attributes` and
`relationships`, with includes in a separate `included` list. AshRest sends records as plain
objects, the shape most REST clients already expect, and keeps what Ash gives you underneath:
policies and field policies decide what each actor sees, and the OpenAPI document is built
from the same resources.

- **Every record of a type has the same keys.** A field the actor may not see is `null`, like
  one with no value, so the OpenAPI document can mark every field `required` and type it as
  nullable wherever it may be hidden, saying who gets it from your field policies. A generated
  client never promises a value the viewer can't see.
- **Includes are an allowlist.** A resource lists the relationship paths a request may include;
  anything else is a 400, so a client can't walk the graph.
- **Errors opt in.** An error reaches the client in its own words only if it implements
  `AshRest.ToRestError`. Anything else gets a generic message with an id, and is logged under
  that id.
- **Routes are checked at compile time.** Each route must name a public action of a type it can
  run, each path param something the action takes, and no two routes may answer the same
  method and path or share an operation id.
- **Operation ids are named for clients.** Each route's `operationId` (`getUser`, `createPost`)
  is what a generated client names its function, and can be set with `operation_id`.
- **Reads carry an `ETag`**, and a matching `If-None-Match` gets a 304. A route's
  `cache_control` sets its `Cache-Control`, as a value or worked out from the request.
- **A write finds its record with any read.** An update or destroy passes the path params that
  are arguments of its `read_action` (the primary read by default) to that read, so a path can
  name a record by something other than a field, such as `me` for the actor.
- **A path param can be named for its resource.** A base route's `param`, as Phoenix's
  `resources` takes one, names the path param that holds the primary key: with
  `param :report_id`, `/reports/:report_id` finds a report by its `id`. A route whose action
  or `read_action` takes an argument of that name gets it as that argument instead.
- **A write can answer with more than its body.** A write route's `on_success` gets the conn
  and what the action returned before the answer is sent, to set what a body can't carry, such
  as the session cookie a sign-in starts, and the actor a generic action's answer is loaded for.

Routes are `get` and `index` over read actions, `post` over create actions, `patch` and `put`
over update actions, and `delete` over destroy actions; `post` and `delete` also run updates
that add to or take away from what a record holds;
each but `index` also runs generic actions, and a generic action behind `get` takes its inputs
from the query and answers with an `ETag`, like a read. `mix ash_rest.open_api` writes the OpenAPI 3.1 document to a file, or with
`--check` fails when it is out of date.

## Installation

```elixir
def deps do
  [
    {:ash_rest, "~> 0.1"}
  ]
end
```

Add `:ash_rest` to `import_deps` in `.formatter.exs`.

## Usage

Describe how a resource is sent:

```elixir
defmodule MyApp.Accounts.User do
  use Ash.Resource,
    domain: MyApp.Accounts,
    extensions: [AshRest.Resource]

  rest do
    load [:age]
    includes profile: [:images]
  end
end
```

Declare routes on the domain:

```elixir
defmodule MyApp.Accounts do
  use Ash.Domain, extensions: [AshRest.Domain]

  rest do
    routes do
      base_route "/users", MyApp.Accounts.User do
        get :read
        index :read
      end
    end
  end
end
```

Serve them with a router, and forward to it after whatever sets the actor:

```elixir
defmodule MyAppWeb.RestRouter do
  use AshRest.Router,
    otp_app: :my_app,
    domains: [MyApp.Accounts],
    open_api: "/open_api"
end

# in your Phoenix router
scope "/api" do
  pipe_through [:api, :set_actor]
  forward "/", MyAppWeb.RestRouter
end
```

`GET /api/users/:id?include=profile.images` answers:

```json
{
  "id": "…",
  "name": "Ada",
  "age": 36,
  "profile": { "id": "…", "bio": null, "images": [] }
}
```

A paginated index answers `{"results": [...], "has_more": true}`, paged with `?limit=` and
`?offset=`. Errors answer `{"errors": [{"code", "message", "fields"}]}`.

## Uploads

A write whose inputs include an `Ash.Type.File` (or an array of them) takes a
`multipart/form-data` body, and the OpenAPI document says so, with each file a binary string.
OpenAPI sends an array as one part per item under the field's name, which Plug's own reading
collapses to the last; when something parses the body before the router, as Phoenix's endpoint
does, give its multipart parser `AshRest.Multipart`:

```elixir
plug Plug.Parsers,
  parsers: [:json, {:multipart, multipart_to_params: {AshRest.Multipart, :to_params, []}}],
  pass: ["*/*"],
  json_decoder: Jason
```

## Errors

Implement `AshRest.ToRestError` for your own errors to show them:

```elixir
defimpl AshRest.ToRestError, for: MyApp.Errors.SlotTaken do
  def to_rest_error(_error) do
    %AshRest.Error{status: 409, code: "slot_taken", message: "That slot is taken", fields: [:starts_at]}
  end
end
```

AshRest implements it for Ash's own input errors (invalid and required arguments and
attributes, bad filter values and primary keys, unknown inputs), not-found, and forbidden.

## Reference

- [AshRest.Resource DSL](documentation/dsls/DSL-AshRest.Resource.md)
- [AshRest.Domain DSL](documentation/dsls/DSL-AshRest.Domain.md)
