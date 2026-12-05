# Rules for working with AshRest

- AshRest serves plain-JSON REST over Ash read actions. Add `AshRest.Resource` to a resource and
  `AshRest.Domain` to its domain, declare routes in the domain's `rest > routes`, and serve them
  with a module that `use`s `AshRest.Router`.
- Routes are `get` (one record, 404 when none is readable) and `index` (a list, or
  `{results, has_more}` for a paginated action). Path params must be arguments of the action or
  public attributes; they filter the read otherwise. Query params only reach the action as
  arguments.
- Only public attributes, the resource's `rest > load` calculations and aggregates, and
  included relationships are sent. Add a calculation to `load` to send it; never rely on it
  being loaded by a preparation.
- A request may include only the relationship paths in the resource's `rest > includes`.
- Fields the actor may not see are omitted, not `null`. Gate fields with field policies; give
  each field policy a `description` so the OpenAPI document can say who sees the field.
- Only errors implementing `AshRest.ToRestError` reach clients in their own words. Implement it
  for errors meant for clients, and never send a value or query in the message.
