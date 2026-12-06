defmodule Flirtual.Connections.Connection.LinkWithToken do
  @moduledoc """
  Links the account a native sign-in SDK's id token vouches for to the actor
  (`Flirtual.Connections.NativeToken`, `Flirtual.Connections.Grant`).
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Connections.{Grant, NativeToken, Refused}

  @impl true
  def run(input, _options, context) do
    argument = &Ash.ActionInput.get_argument(input, &1)
    type = argument.(:provider)

    with {:ok, account} <-
           NativeToken.verify(type, argument.(:id_token), argument.(:authorization_code)) do
      case Grant.resolve(context.actor, account, type) do
        {:ok, status} -> {:ok, status}
        {:error, {:refused, reason, _connection}} -> {:error, Refused.exception(reason: reason)}
      end
    end
  end
end
