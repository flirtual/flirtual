# Changelog

## Unreleased

- Breaking: errors no longer carry a `message`, only their `code`, `fields` and `id`, and
  `AshRest.Error.message/1` and `interpolate/2` are gone.
- Breaking: Ash's own input errors name the field in their code, `title_required` or
  `title_invalid`, not `required`, `invalid_argument` or `invalid_attribute`.
- `on_success` on `post`, `patch` and `delete` routes: a function given the conn and what the
  action returned once it succeeds, returning the conn to answer on, as for a session cookie. A generic action's answer is
  loaded for that conn's actor, so a sign-in answers as the user it signed in.
- `max_body_length` router option, for writes whose JSON body may pass Plug's 8 MB default.
- `get` routes over generic actions that return something, taking their inputs from the query
  and path and answering with an `ETag`.
- `cache_control` on `get` and `index` routes: a `Cache-Control` value, or a function of the
  request's query or input that works one out.
- A struct an action answers with lists every field as required in the OpenAPI document,
  nullable where it may be nil, as the router always sends them.
- `multipart/form-data` bodies for writes that take `Ash.Type.File` inputs, documented as such,
  with `AshRest.Multipart` to read an array sent as repeated parts.
- A request refused by policy without an actor answers 401 `unauthenticated`, not 403, as
  does a read whose filter needs an actor (`Ash.Error.Query.ReadActionRequiresActor`).
- The OpenAPI document is built from the routed actions alone, so a generic action's result type
  is documented even on a resource reached through another's relationship first.
- An update or destroy refused by policy answers 403 `forbidden` (401 without an actor) even when
  its input is invalid, not the input's errors, which Ash works out from the stored record.

## v0.1.0

- `get` and `index` routes over read actions, with offset pagination.
- `post`, `patch` and `delete` routes over create, update, destroy and generic actions, taking
  their inputs from a JSON body.
- Plain-JSON serialization that sends `null` for fields the actor may not see, as for fields
  with no value.
- Include allowlists per resource.
- Errors shown through the `AshRest.ToRestError` protocol, with a generic, logged fallback.
- OpenAPI 3.1 document, with field visibility read from field policies, request bodies from
  action inputs, and `operationId`s named for generated clients.
- `mix ash_rest.open_api`, which writes the document or checks that a written one is current.
- Weak `ETag`s and 304 answers.
