defmodule Flirtual.Accounts.Actions.SignInWithProvider do
  @moduledoc """
  Signs in with the id token a native sign-in SDK gave (`Flirtual.Connections.NativeToken`), as
  the user its account is linked to; with `signup`, an account it isn't linked to makes them one
  (`Flirtual.Connections.Grant`). The user comes back as `StrategyAction.signed_in/2` gives
  them, with the provider as the login's `method`, and the `device_id`, in metadata.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Accounts
  alias Flirtual.Accounts.{Actions.StrategyAction, Sessions, User}
  alias Flirtual.Connections.{Grant, NativeToken}
  alias Flirtual.Errors.Failed

  @impl true
  def run(input, _options, _context) do
    argument = &Ash.ActionInput.get_argument(input, &1)
    type = argument.(:provider)
    # Not the whole context, which would record the login as whoever is still signed in.
    origin = Map.take(input.context, [:ip, :region, :platform])

    with {:ok, account} <- verify(type, argument, origin),
         {:ok, {_signed_in_or_up, user}} <-
           resolve(account, type, argument.(:signup), argument.(:notifications)),
         {:ok, token, _claims} <- Sessions.start(user.id),
         {:ok, user} <- StrategyAction.signed_in(%User{id: user.id}, token) do
      {:ok,
       user
       |> Ash.Resource.put_metadata(:method, type)
       |> Ash.Resource.put_metadata(:device_id, argument.(:device_id))}
    end
  end

  defp verify(type, argument, origin) do
    with {:error, error} <-
           NativeToken.verify(type, argument.(:id_token), argument.(:authorization_code)) do
      if NativeToken.refused?(error),
        do: Accounts.record_login!(%{method: type}, context: origin)

      {:error, error}
    end
  end

  defp resolve(account, type, signup, notifications) do
    case Grant.resolve(nil, account, type, signup: signup, notifications: notifications) do
      {:ok, outcome} ->
        {:ok, outcome}

      {:error, :connection_no_account} ->
        {:error, Failed.exception(status: 404, code: :connection_no_account)}

      {:error, {:sign_up, error}} ->
        {:error, error}
    end
  end
end
