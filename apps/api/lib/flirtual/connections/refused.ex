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

  def message(%{reason: reason}), do: "Connection refused: #{reason}"
end

defimpl AshRest.ToRestError, for: Flirtual.Connections.Refused do
  def to_rest_error(error) do
    %AshRest.Error{
      status: 400,
      code: Atom.to_string(error.reason)
    }
  end
end
