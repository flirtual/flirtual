defmodule Flirtual.Accounts.Actions.SendPhoneCode do
  @moduledoc """
  Texts a sign-in code to a mobile number, for someone who passed Turnstile: the phone
  strategy's request, for an account or one about to be made. Answers with the number as it
  was texted.
  """
  use Ash.Resource.Actions.Implementation

  alias AshAuthentication.Errors.SenderFailed
  alias AshAuthentication.Strategy
  alias Flirtual.Accounts.Actions.SignInWithPhoneCode
  alias Flirtual.Errors.{Failed, InvalidInput}
  alias Flirtual.Turnstile

  @impl true
  def run(input, _options, context) do
    with :ok <- SignInWithPhoneCode.available(),
         :ok <- human(Ash.ActionInput.get_argument(input, :captcha)),
         {:ok, phone_number} <-
           SignInWithPhoneCode.parse(Ash.ActionInput.get_argument(input, :phone_number)),
         :ok <- request(phone_number, context) do
      {:ok, %{phone_number: phone_number}}
    end
  end

  defp human(captcha) do
    if Turnstile.valid?(captcha),
      do: :ok,
      else: {:error, InvalidInput.exception(field: :captcha, code: :turnstile_invalid)}
  end

  defp request(phone_number, context) do
    case Strategy.action(
           SignInWithPhoneCode.strategy(),
           :request,
           %{"phone_number" => phone_number},
           Ash.Context.to_opts(context)
         ) do
      :ok ->
        :ok

      {:error, %SenderFailed{reason: reason}} ->
        {:error, Failed.exception(status: 502, code: reason)}

      {:error, error} ->
        {:error, error}
    end
  end
end
