defmodule AshRest do
  @moduledoc """
  Plain-JSON REST for Ash resources, beside `AshJsonApi` and `AshGraphql`.

  A domain declares routes with `AshRest.Domain`, a resource how it is sent with
  `AshRest.Resource`, and `AshRest.Router` serves both with an OpenAPI document. Records are
  plain objects; what the actor may not see is left out and what has no value is `null`, so a
  client can tell the two apart (`AshRest.Serializer`). Relationships come only when the route
  or `?include=` asks, from the paths the resource offers (`AshRest.Includes`). Answers carry
  an `ETag`, and errors have one shape (`AshRest.Error`).

  Reads only, for now: `get` and `index` routes over read actions.
  """
end
