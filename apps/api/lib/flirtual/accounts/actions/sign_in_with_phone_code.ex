defmodule Flirtual.Accounts.Actions.SignInWithPhoneCode do
  @moduledoc """
  Signs in with a code texted by `SendPhoneCode`: the phone strategy's sign-in, which makes the
  account when the number has none, but only when `signup` says that's wanted. The user comes
  back as `StrategyAction.signed_in/2` gives them, with the `device_id` they signed in from in
  metadata, for the login record.
  """
  use Ash.Resource.Actions.Implementation

  alias AshAuthentication.Errors.{AuthenticationFailed, InvalidToken}
  alias AshAuthentication.{Info, Strategy}
  alias AshAuthentication.Strategy.Otp
  alias Flirtual.Accounts.{Actions.StrategyAction, Token, User}
  alias Flirtual.Errors.{Failed, InvalidInput}
  alias Flirtual.{Features, Notify, Phone}

  require Ash.Query

  @impl true
  def run(input, _options, context) do
    argument = &Ash.ActionInput.get_argument(input, &1)

    with :ok <- available(),
         {:ok, phone_number} <- parse(argument.(:phone_number)),
         :ok <- valid_code(phone_number, argument.(:code)),
         :ok <- registered(phone_number, argument.(:signup)),
         {:ok, %{__metadata__: %{token: token}} = user} <-
           sign_in(phone_number, argument.(:code), context),
         {:ok, user} <- StrategyAction.signed_in(user, token) do
      {:ok, Ash.Resource.put_metadata(user, :device_id, argument.(:device_id))}
    end
  end

  def strategy, do: Info.strategy!(User, :phone)

  @doc "Whether this deployment signs in by phone: the feature, and somewhere to text from."
  def available do
    if Features.login?(:phone) and Notify.configured?(),
      do: :ok,
      else: {:error, Failed.exception(status: 403, code: :phone_login_disabled)}
  end

  @doc "A mobile number, in E.164."
  def parse(input) do
    with {:error, reason} <- Phone.parse(input),
         do: {:error, InvalidInput.exception(field: :phone_number, code: reason)}
  end

  defp valid_code(phone_number, code) do
    jti =
      Otp.compute_deterministic_jti_for_identity(
        strategy(),
        phone_number,
        Otp.normalize_otp(strategy(), code)
      )

    if Token
       |> Ash.Query.filter(jti == ^jti and purpose == "otp" and expires_at > now())
       |> Ash.exists?(authorize?: false),
       do: :ok,
       else: {:error, InvalidInput.exception(field: :code, code: :verification_invalid_code)}
  end

  defp registered(phone_number, signup) do
    if signup or
         Ash.exists?(Ash.Query.filter(User, phone_number == ^phone_number), authorize?: false),
       do: :ok,
       else: {:error, InvalidInput.exception(field: :phone_number, code: :phone_not_registered)}
  end

  defp sign_in(phone_number, code, context) do
    case Strategy.action(
           strategy(),
           :sign_in,
           %{"phone_number" => phone_number, "otp" => code},
           Ash.Context.to_opts(context)
         ) do
      # The strategy wraps whatever refused the sign-in; only a code it rejected is the code's fault.
      {:error, %AuthenticationFailed{caused_by: %{errors: errors} = cause}} ->
        if Enum.all?(errors, &match?(%InvalidToken{}, &1)),
          do: {:error, InvalidInput.exception(field: :code, code: :verification_invalid_code)},
          else: {:error, cause}

      result ->
        result
    end
  end
end
