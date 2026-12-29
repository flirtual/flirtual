defmodule Flirtual.Accounts.Actions.SignInWithPassword do
  @moduledoc """
  Signs in with a username or email and a password, for someone who passed Turnstile. Five
  tries every fifteen minutes from each network; past that, the account's addresses and regions
  stop being trusted, so its next sign-in needs a code.

  Unless the account was seen in the region, or signed in from the address (never a Tor exit),
  it doesn't sign in yet: it emails a code and answers with the `verification` to finish with
  (`verify_sign_in`). Otherwise it answers with the `user` as `StrategyAction.signed_in/2` gives
  them, with the `device_id` they signed in from in metadata. A password Have I Been Pwned lists
  still signs in, and its session says so.
  """
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Flirtual.Accounts
  alias Flirtual.Accounts.{Actions.StrategyAction, Login, PasswordHash, Sessions, User}
  alias Flirtual.Errors.{Failed, InvalidInput}
  alias Flirtual.{Features, IpAddress, LeakedPasswords, Turnstile}

  @window :timer.minutes(15)
  @limit 5

  @impl true
  def run(input, _options, _context) do
    argument = &Ash.ActionInput.get_argument(input, &1)
    # Not the whole context, which would record the login as whoever is still signed in.
    origin = Map.take(input.context, [:ip, :region, :platform])
    login = String.trim(argument.(:login))
    password = argument.(:password)
    device_id = argument.(:device_id)

    with :ok <- available(),
         :ok <- limit(login, origin),
         :ok <- human(argument.(:captcha)),
         {:ok, user} <- authenticate(login, password, origin, device_id) do
      leaked_password = LeakedPasswords.leaked?(password)

      if needs_verification?(user, origin) do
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
        if user = Accounts.get_user_by_login!(login), do: untrust(user.id)
        {:error, Failed.exception(status: 429, code: :login_rate_limit)}
    end
  end

  defp human(captcha) do
    if Turnstile.valid?(captcha),
      do: :ok,
      else: {:error, InvalidInput.exception(field: :captcha, code: :turnstile_invalid)}
  end

  defp authenticate(login, password, origin, device_id) do
    user = Accounts.get_user_by_login!(login)

    if PasswordHash.valid?(password, user && user.password_hash) do
      if PasswordHash.outdated?(user.password_hash),
        do: Accounts.rehash_password(user, password)

      {:ok, user}
    else
      Accounts.record_login!(
        %{user_id: user && user.id, method: :password, device_id: device_id},
        context: origin
      )

      {:error, Failed.exception(status: 401, code: :invalid_credentials)}
    end
  end

  @doc """
  Stops trusting the account's addresses and regions, so each asks for a code again: after too
  many wrong guesses, or a password reset, either of which may be shutting someone else out.
  """
  def untrust(user_id) do
    Login
    |> Ash.Query.for_read(:trusted, %{user_id: user_id})
    |> Accounts.untrust_logins!()

    User
    |> Ash.Query.filter(id == ^user_id)
    |> Ash.bulk_update!(:clear_regions, %{}, strategy: :atomic, authorize?: false)

    :ok
  end

  # Review accounts sign in without codes.
  defp needs_verification?(user, origin) do
    :review not in user.tags and not trusted_region?(user, origin[:region]) and
      not trusted_address?(user, origin)
  end

  defp trusted_region?(_user, region) when region in [nil, "Unknown", "Tor"], do: false
  defp trusted_region?(user, region), do: region in user.regions

  defp trusted_address?(_user, %{region: "Tor"}), do: false

  defp trusted_address?(user, origin) do
    Login
    |> Ash.Query.for_read(:trusted, %{user_id: user.id, ip_address: origin[:ip]})
    |> Ash.exists?()
  end

  defp verification(origin, user, device_id, leaked_password) do
    with {:ok, login} <-
           Accounts.record_login(
             %{user_id: user.id, status: :unverified, method: :password, device_id: device_id},
             context: origin
           ),
         {:ok, _verification} <- Accounts.issue_sign_in_code(login.id, leaked_password) do
      {:ok, %Ash.Union{type: :verification, value: %{login_id: login.id, email: user.email}}}
    end
  end
end
