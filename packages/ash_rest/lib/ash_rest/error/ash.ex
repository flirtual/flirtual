# The Ash errors a client can act on, by code and field: never the value or query that caused one.
# The code names the field too (`title_required`), so a client can word each one from it alone.

defimpl AshRest.ToRestError,
  for: [
    Ash.Error.Query.InvalidArgument,
    Ash.Error.Action.InvalidArgument,
    Ash.Error.Changes.InvalidArgument
  ] do
  def to_rest_error(error) do
    AshRest.Error.invalid_input(error.field, "invalid")
  end
end

defimpl AshRest.ToRestError, for: Ash.Error.Changes.InvalidAttribute do
  def to_rest_error(error) do
    AshRest.Error.invalid_input(error.field, "invalid")
  end
end

defimpl AshRest.ToRestError, for: [Ash.Error.Query.Required, Ash.Error.Changes.Required] do
  def to_rest_error(error) do
    AshRest.Error.invalid_input(error.field, "required")
  end
end

defimpl AshRest.ToRestError, for: Ash.Error.Query.InvalidFilterValue do
  def to_rest_error(_error) do
    %AshRest.Error{
      status: 400,
      code: "invalid_filter_value"
    }
  end
end

defimpl AshRest.ToRestError, for: Ash.Error.Invalid.InvalidPrimaryKey do
  def to_rest_error(_error) do
    %AshRest.Error{status: 400, code: "invalid_primary_key"}
  end
end

defimpl AshRest.ToRestError, for: Ash.Error.Invalid.NoSuchInput do
  def to_rest_error(error) do
    %AshRest.Error{
      status: 400,
      code: "no_such_input",
      fields: List.wrap(error.input)
    }
  end
end

defimpl AshRest.ToRestError, for: Ash.Error.Query.NotFound do
  def to_rest_error(_error) do
    AshRest.Error.not_found()
  end
end

defimpl AshRest.ToRestError,
  for: [Ash.Error.Forbidden.Policy, Ash.Error.Forbidden.ForbiddenField] do
  def to_rest_error(_error) do
    %AshRest.Error{status: 403, code: "forbidden"}
  end
end

defimpl AshRest.ToRestError, for: Ash.Error.Query.ReadActionRequiresActor do
  # Raised before any policy runs, by a read whose filter needs the actor.
  def to_rest_error(_error), do: AshRest.Error.unauthenticated()
end

defimpl AshRest.ToRestError, for: Ash.Error.Changes.InvalidRelationship do
  def to_rest_error(error) do
    %AshRest.Error{
      status: 400,
      code: "invalid_relationship",
      fields: List.wrap(error.relationship)
    }
  end
end
