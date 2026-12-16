defmodule Flirtual.Accounts.Actions.ResendSignInCode do
  @moduledoc "Emails a new code for a password sign-in waiting on one (`SignInWithPassword`)."
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Accounts
  alias Flirtual.Errors.InvalidInput

  @impl true
  def run(input, _options, _context) do
    with {:ok, %{status: :unverified} = login} <-
           Accounts.get_login(Ash.ActionInput.get_argument(input, :login_id)),
         {:ok, _verification} <- Accounts.issue_sign_in_code(login.id) do
      :ok
    else
      {:ok, _login} -> invalid()
      {:error, error} -> {:error, error}
    end
  end

  defp invalid,
    do: {:error, InvalidInput.exception(field: :login_id, code: :verification_invalid_code)}
end
