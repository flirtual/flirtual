defmodule Flirtual.Accounts.Actions.SignInWithPasskey do
  @moduledoc """
  Signs in with a passkey: the strategy's sign-in, against the challenge the token carries.
  The user comes back as `StrategyAction.signed_in/2` gives them, with the `device_id` they
  signed in from in metadata, for the login record.
  """
  use Ash.Resource.Actions.Implementation

  alias AshAuthentication.Errors.AuthenticationFailed
  alias AshAuthentication.Strategy
  alias Flirtual.Errors.InvalidInput
  alias Flirtual.Accounts.{Actions.StrategyAction, PasskeyChallenge}

  @impl true
  def run(input, _options, context) do
    params =
      Map.new(
        [:raw_id, :authenticator_data, :signature, :client_data_json],
        &{to_string(&1), Ash.ActionInput.get_argument(input, &1)}
      )

    with {:ok, challenge} <-
           PasskeyChallenge.redeem(
             Ash.ActionInput.get_argument(input, :challenge),
             :authentication
           ),
         {:ok, %{__metadata__: %{token: token}} = user} <-
           Strategy.action(
             PasskeyChallenge.strategy(),
             :sign_in,
             params,
             [challenge: challenge] ++ Ash.Context.to_opts(context)
           ),
         {:ok, user} <- StrategyAction.signed_in(user, token) do
      {:ok,
       Ash.Resource.put_metadata(
         user,
         :device_id,
         Ash.ActionInput.get_argument(input, :device_id)
       )}
    else
      {:error, %AuthenticationFailed{}} ->
        {:error, InvalidInput.exception(field: :signature, code: :passkey_login_failed)}

      error ->
        error
    end
  end
end
