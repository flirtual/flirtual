defmodule Flirtual.Errors.InvalidInput do
  @moduledoc """
  An input refused for a reason the client shows in its own words: `code` names the reason
  (`invalid_password`, `email_in_use`) and is the key the frontend translates under `errors.`.
  """
  use Splode.Error, fields: [:field, :code], class: :invalid

  def message(error), do: "#{error.field}: #{error.code}"
end

defimpl AshRest.ToRestError, for: Flirtual.Errors.InvalidInput do
  def to_rest_error(error) do
    %AshRest.Error{
      status: 400,
      code: to_string(error.code),
      message: Flirtual.Errors.InvalidInput.message(error),
      fields: [error.field]
    }
  end
end
