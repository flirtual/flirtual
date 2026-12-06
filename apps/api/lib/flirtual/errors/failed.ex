defmodule Flirtual.Errors.Failed do
  @moduledoc """
  A request that couldn't be done, for a reason the client shows in its own words: `code`
  names it (`sms_failed`) and is the key the frontend translates under `errors.`; `status` is
  the HTTP status it answers with.
  """
  use Splode.Error, fields: [:status, :code], class: :forbidden

  def message(error), do: to_string(error.code)
end

defimpl AshRest.ToRestError, for: Flirtual.Errors.Failed do
  def to_rest_error(error) do
    %AshRest.Error{
      status: error.status,
      code: to_string(error.code),
      message: Flirtual.Errors.Failed.message(error)
    }
  end
end
