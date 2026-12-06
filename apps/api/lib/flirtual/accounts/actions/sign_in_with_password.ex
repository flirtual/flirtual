defmodule Flirtual.Accounts.Actions.SignInWithPassword do
  @moduledoc """
  Signs in with a username or email and a password, for someone who passed Turnstile. Five
  tries every fifteen minutes from each network; past that, the account's devices are forgotten
  (`Flirtual.User.Login.untrust/1`), so its next sign-in from anywhere new needs a code.

  From somewhere the account hasn't signed in from, it doesn't sign in yet: it emails a code and
  answers with the `verification` to finish with (`verify_sign_in`). Otherwise it answers with
  the `user` as `StrategyAction.signed_in/2` gives them, with the `device_id` they signed in from
  in metadata. A password Have I Been Pwned lists still signs in, and its session says so.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Accounts.{Actions.StrategyAction, Sessions, User}
  alias Flirtual.Errors.{Failed, InvalidInput}
  alias Flirtual.{Features, IpAddress, LeakedPasswords, Turnstile, Users}
  alias Flirtual.User.{Login, Verification}

  @window :timer.minutes(15)
  @limit 5

  @impl true
  def run(input, _options, _context) do
    argument = &Ash.ActionInput.get_argument(input, &1)
    origin = input.context
    login = String.trim(argument.(:login))
    password = argument.(:password)
    device_id = argument.(:device_id)

    with :ok <- available(),
         :ok <- limit(login, origin),
         :ok <- human(argument.(:captcha)),
         {:ok, user} <- authenticate(login, password, origin, device_id) do
      leaked_password = LeakedPasswords.leaked?(password)

      if Login.needs_verification?(user, origin) do
        verification(origin, user, device_id, leaked_password)
      else
        with {:ok, user} <- sign_in(user.id, device_id, leaked_password: leaked_password),
             do: {:ok, %Ash.Union{type: :user, value: user}}
      end
    end
  end

  @doc """
  Signs the user in, giving them as `StrategyAction.signed_in/2` does, with `device_id` in
  metadata; `options` go to `Sessions.start/2`.
  """
  def sign_in(user_id, device_id, options) do
    with {:ok, token, _claims} <- Sessions.start(user_id, options),
         {:ok, user} <- StrategyAction.signed_in(%User{id: user_id}, token),
         do: {:ok, Ash.Resource.put_metadata(user, :device_id, device_id)}
  end

  defp available do
    if Features.login?(:email),
      do: :ok,
      else: {:error, Failed.exception(status: 403, code: :email_login_disabled)}
  end

  defp limit(login, origin) do
    case ExRated.check_rate("login:#{IpAddress.normalize(origin[:ip])}", @window, @limit) do
      {:ok, _count} ->
        :ok

      {:error, _count} ->
        if user = find(login), do: Login.untrust(user.id)
        {:error, Failed.exception(status: 429, code: :login_rate_limit)}
    end
  end

  defp human(captcha) do
    if Turnstile.valid?(captcha),
      do: :ok,
      else: {:error, InvalidInput.exception(field: :captcha, code: :turnstile_invalid)}
  end

  defp authenticate(login, password, origin, device_id) do
    case Users.get_by_login_and_password(login, password) do
      %Flirtual.User{} = user ->
        {:ok, user}

      _ ->
        user = find(login)

        Login.log_login_attempt(origin, user && user.id, nil,
          method: :password,
          device_id: device_id
        )

        {:error, Failed.exception(status: 401, code: :invalid_credentials)}
    end
  end

  defp find(login), do: Users.get_by_username(login) || Users.get_by_email(login)

  defp verification(origin, user, device_id, leaked_password) do
    case Verification.send_verification(origin, user, device_id, leaked_password) do
      {:ok, login_id} ->
        {:ok, %Ash.Union{type: :verification, value: %{login_id: login_id, email: user.email}}}

      {:error, code} ->
        {:error, Failed.exception(status: status(code), code: code)}
    end
  end

  @doc "The status a code from `Flirtual.User.Verification` answers with."
  def status(:verification_rate_limit), do: 429
  def status(:verification_email_failed), do: 502
  def status(:verification_invalid_code), do: 400
end
