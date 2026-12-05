# Rules for working with AshRest

- AshRest serves plain-JSON REST over Ash actions. Add `AshRest.Resource` to a resource and
  `AshRest.Domain` to its domain, declare routes in the domain's `rest > routes`, and serve them
  with a module that `use`s `AshRest.Router`.
- Routes are `get` (one record, 404 when none is readable) and `index` (a list, or
  `{results, has_more}` for a paginated action) over reads, and `get` also over a generic
  action that returns something, a computed view taking its inputs from the query and path;
  `post` over a create (201); `patch` over an update and `delete` over a destroy (204), each on
  the record its path names, 404 when the actor can't read it; and `post`, `patch` and `delete`
  over a generic action (200 with its result, 204 without), its path params as arguments.
  Writes, deletes included, take their other inputs from a JSON object body.
  Path params must be arguments or inputs of the action, or public attributes that find the
  record. Query params only reach a read as arguments.
- Each route's `operationId` is the function name a generated client gives it. Set
  `operation_id` when the default (`getUser`, `listPost`, `createPost`) reads badly.
- A write that must change the response beyond its body (a session cookie after sign-in) sets
  `on_success: {module, function, args}` on its `post`, `patch` or `delete` route; it is called
  with the conn and the action's result, and only when the action succeeds. A generic action's
  answer is loaded for the actor on the conn it returns, so set the new user as actor there too.
- Only public attributes, the resource's `rest > load` calculations and aggregates, and
  included relationships are sent. Add a calculation to `load` to send it; never rely on it
  being loaded by a preparation.
- A request may include only the relationship paths in the resource's `rest > includes`.
- Fields the actor may not see are `null`, and typed nullable in the OpenAPI document. Gate
  fields with field policies; give each field policy a `description` so the document can say
  who sees the field.
- Check the written document in CI with `mix ash_rest.open_api <Router> --output <file> --check`.
- Only errors implementing `AshRest.ToRestError` reach clients in their own words. Implement it
  for errors meant for clients, and never send a value or query in the message.
