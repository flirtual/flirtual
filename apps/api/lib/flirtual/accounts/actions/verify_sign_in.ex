defmodule Flirtual.Accounts.Actions.VerifySignIn do
  @moduledoc """
  Finishes a password sign-in from somewhere new with the code `SignInWithPassword` emailed: signs
  in, answering as `SignInWithPassword` does, with the `login_id` it finishes in metadata, so the
  login waiting on the code is recorded as the session's. Ten tries every twelve hours; past
  that, the account's devices are forgotten, as when guessing passwords.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Accounts.Actions.SignInWithPassword
  alias Flirtual.Errors.{Failed, InvalidInput}
  alias Flirtual.User.{Login, Verification}

  @impl true
  def run(input, _options, _context) do
    login_id = Ash.ActionInput.get_argument(input, :login_id)

    with %Login{user_id: user_id, device_id: device_id} <- Login.get(login_id),
         {:ok, verification} <-
           Verification.verify(login_id, Ash.ActionInput.get_argument(input, :code)),
         {:ok, user} <-
           SignInWithPassword.sign_in(user_id, device_id,
             leaked_password: verification.leaked_password
           ) do
      {:ok, Ash.Resource.put_metadata(user, :login_id, login_id)}
    else
      nil ->
        invalid()

      {:error, :verification_rate_limit} ->
        if login = Login.get(login_id), do: Login.untrust(login.user_id)
        {:error, Failed.exception(status: 429, code: :verification_rate_limit)}

      {:error, code} when is_atom(code) ->
        invalid()

      {:error, error} ->
        {:error, error}
    end
  end

  defp invalid,
    do: {:error, InvalidInput.exception(field: :code, code: :verification_invalid_code)}
end
