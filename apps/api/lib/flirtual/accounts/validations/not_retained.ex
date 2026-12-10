defmodule Flirtual.Accounts.Validations.NotRetained do
  @moduledoc """
  Refuses to erase an account kept until a date still to come (`retainUser`), as
  `account_retained`.
  """
  use Ash.Resource.Validation

  alias Flirtual.Accounts.User
  alias Flirtual.Errors.Failed

  @impl true
  def validate(changeset, _options, _context) do
    if User.retained?(changeset.data),
      do: {:error, Failed.exception(status: 409, code: :account_retained)},
      else: :ok
  end
end
