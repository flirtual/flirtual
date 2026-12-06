defmodule Flirtual.Accounts.Actions.ResendSignInCode do
  @moduledoc "Emails a new code for a password sign-in waiting on one (`SignInWithPassword`)."
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Accounts.Actions.SignInWithPassword
  alias Flirtual.Errors.Failed
  alias Flirtual.User.Verification

  @impl true
  def run(input, _options, _context) do
    case Verification.resend_verification(Ash.ActionInput.get_argument(input, :login_id)) do
      {:ok, _login_id} ->
        :ok

      {:error, code} ->
        {:error, Failed.exception(status: SignInWithPassword.status(code), code: code)}
    end
  end
end
