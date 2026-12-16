defmodule Flirtual.Accounts.Actions.VerifySignIn do
  @moduledoc """
  Finishes a password sign-in from somewhere new with the code `SignInWithPassword` emailed: signs
  in, answering as `SignInWithPassword` does, with the `login_id` it finishes in metadata, so the
  login waiting on the code is recorded as the session's. Ten tries every twelve hours; past
  that, the account's devices are forgotten, as when guessing passwords.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Accounts
  alias Flirtual.Accounts.Actions.SignInWithPassword
  alias Flirtual.Errors.{Failed, InvalidInput}

  @twelve_hours :timer.hours(12)

  @impl true
  def run(input, _options, _context) do
    login_id = Ash.ActionInput.get_argument(input, :login_id)
    code = Ash.ActionInput.get_argument(input, :code)

    with {:ok, %{status: :unverified} = login} <- Accounts.get_login(login_id),
         :ok <- limit(login.user_id),
         {:ok, verification} <- Accounts.get_sign_in_code(login_id),
         true <- Plug.Crypto.secure_compare(code, verification.code),
         {:ok, user} <-
           SignInWithPassword.sign_in(login.user_id, login.device_id,
             leaked_password: verification.leaked_password
           ) do
      {:ok, Ash.Resource.put_metadata(user, :login_id, login_id)}
    else
      {:error, error} -> {:error, error}
      _ -> invalid()
    end
  end

  defp limit(user_id) do
    case ExRated.check_rate("verify:#{user_id}", @twelve_hours, 10) do
      {:ok, _count} ->
        :ok

      {:error, _count} ->
        SignInWithPassword.untrust(user_id)
        {:error, Failed.exception(status: 429, code: :verification_rate_limit)}
    end
  end

  defp invalid,
    do: {:error, InvalidInput.exception(field: :code, code: :verification_invalid_code)}
end
