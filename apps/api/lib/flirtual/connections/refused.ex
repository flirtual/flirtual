defmodule Flirtual.Connections.Refused do
  @moduledoc """
  A connection change the rules don't allow. `reason` is the code clients translate, as
  `errors.connection_in_use` in the frontend's messages.
  """
  use Splode.Error, fields: [:reason], class: :invalid

  @type reason ::
          :connection_in_use
          | :connection_email_required
          | :connection_email_change_required
          | :provider_not_found

  def message(%{reason: :connection_in_use}),
    do: "That account is linked to someone else, and can't be moved."

  def message(%{reason: :connection_email_required}),
    do: "Add an email address before removing this connection."

  def message(%{reason: :connection_email_change_required}),
    do: "Change your email address before removing this connection, since it forwards to it."

  def message(%{reason: :provider_not_found}), do: "That provider isn't available."
end

defimpl AshRest.ToRestError, for: Flirtual.Connections.Refused do
  def to_rest_error(error) do
    %AshRest.Error{
      status: 400,
      code: Atom.to_string(error.reason),
      message: Flirtual.Connections.Refused.message(error)
    }
  end
end
