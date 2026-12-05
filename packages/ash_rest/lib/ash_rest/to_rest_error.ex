defprotocol AshRest.ToRestError do
  @moduledoc """
  How an error is shown to a REST client.

  Only errors that implement this protocol reach the client in their own words. Any other
  error is answered with a generic message and an id, and logged under that id, so an
  exception's message, which may hold a query, a value or a stack, is never sent by accident.

  Implement it for your own errors to expose them:

      defimpl AshRest.ToRestError, for: MyApp.Errors.SlotTaken do
        def to_rest_error(error) do
          %AshRest.Error{status: 409, code: "slot_taken", message: "That slot is taken", fields: [:starts_at]}
        end
      end
  """

  @doc "The error, or errors, to send for this one."
  @spec to_rest_error(t()) :: AshRest.Error.t() | [AshRest.Error.t()]
  def to_rest_error(error)
end
