defmodule AshRest do
  @moduledoc """
  Plain-JSON REST for Ash resources, beside `AshJsonApi` and `AshGraphql`.

  A domain declares routes with `AshRest.Domain`, a resource how it is sent with
  `AshRest.Resource`, and `AshRest.Router` serves both with an OpenAPI document. Records are
  plain objects with the same keys every time: a field the actor may not see is `null`, like
  one with no value, and the document types it nullable and says who sees it
  (`AshRest.Serializer`). Relationships come only when the route or `?include=` asks, from the
  paths the resource offers (`AshRest.Includes`). Reads answer with an `ETag`, and errors have
  one shape (`AshRest.Error`).

  `get` and `index` routes run reads, and `get` also a generic action; `post` runs creates,
  `patch` and `put` updates, and `delete` destroys, and each also generic actions. `post` and
  `delete` also run updates that add to or take away from what a record holds.
  """
end
