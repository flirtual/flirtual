# The Ash errors whose message is safe to show a client: each is built from the field
# and the error's own text, never from the value or query that caused it.

defmodule AshRest.Error.InvalidValue do
  @moduledoc false
  # Ash's own messages for these end with the rejected value, so the message is rebuilt
  # from the field and the rule alone.

  def to_rest_error(error, code) do
    %AshRest.Error{
      status: 400,
      code: code,
      message: message(error),
      fields: List.wrap(error.field)
    }
  end

  defp message(%{field: field, message: message, vars: vars})
       when is_binary(message) and message != "" do
    "Invalid value for #{field}: " <> AshRest.Error.interpolate(message, vars)
  end

  defp message(%{field: field}), do: "Invalid value for #{field}"
end

defimpl AshRest.ToRestError,
  for: [
    Ash.Error.Query.InvalidArgument,
    Ash.Error.Action.InvalidArgument,
    Ash.Error.Changes.InvalidArgument
  ] do
  def to_rest_error(error),
    do: AshRest.Error.InvalidValue.to_rest_error(error, "invalid_argument")
end

defimpl AshRest.ToRestError, for: Ash.Error.Changes.InvalidAttribute do
  def to_rest_error(error),
    do: AshRest.Error.InvalidValue.to_rest_error(error, "invalid_attribute")
end

defimpl AshRest.ToRestError, for: [Ash.Error.Query.Required, Ash.Error.Changes.Required] do
  def to_rest_error(error) do
    %AshRest.Error{
      status: 400,
      code: "required",
      message: "#{error.field} is required",
      fields: [error.field]
    }
  end
end

defimpl AshRest.ToRestError, for: Ash.Error.Query.InvalidFilterValue do
  # Its own message interpolates `context`, which a data layer may set to the whole query.
  def to_rest_error(error) do
    %AshRest.Error{
      status: 400,
      code: "invalid_filter_value",
      message: "Invalid value #{inspect(error.value)}"
    }
  end
end

defimpl AshRest.ToRestError, for: Ash.Error.Invalid.InvalidPrimaryKey do
  def to_rest_error(_error) do
    %AshRest.Error{status: 400, code: "invalid_primary_key", message: "Invalid primary key"}
  end
end

defimpl AshRest.ToRestError, for: Ash.Error.Invalid.NoSuchInput do
  def to_rest_error(error) do
    %AshRest.Error{
      status: 400,
      code: "no_such_input",
      message: "No such input #{error.input}",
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
    %AshRest.Error{status: 403, code: "forbidden", message: "Forbidden"}
  end
end

defimpl AshRest.ToRestError, for: Ash.Error.Query.ReadActionRequiresActor do
  # Raised before any policy runs, by a read whose filter needs the actor.
  def to_rest_error(_error), do: AshRest.Error.unauthenticated()
end

defimpl AshRest.ToRestError, for: Ash.Error.Changes.InvalidRelationship do
  # Its own message may carry the related input it refused.
  def to_rest_error(error) do
    %AshRest.Error{
      status: 400,
      code: "invalid_relationship",
      message: "Invalid value for #{error.relationship}",
      fields: List.wrap(error.relationship)
    }
  end
end
