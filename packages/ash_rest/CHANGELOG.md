# Changelog

## v0.1.0

- `get` and `index` routes over read actions, with offset pagination.
- Plain-JSON serialization that leaves out fields the actor may not see and sends `null` for
  fields with no value.
- Include allowlists per resource.
- Errors shown through the `AshRest.ToRestError` protocol, with a generic, logged fallback.
- OpenAPI 3.0 document, with field visibility read from field policies.
- Weak `ETag`s and 304 answers.
