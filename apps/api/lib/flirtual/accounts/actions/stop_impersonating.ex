defmodule Flirtual.Accounts.Actions.StopImpersonating do
  @moduledoc """
  Ends an admin's acting as someone: their session as that user ends, and they're signed in
  as themselves, answered as `StrategyAction.signed_in/2` gives them.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Accounts.{Actions.StrategyAction, Sessions, User}

  @impl true
  def run(input, _options, _context) do
    %{id: jti, sudoer_id: sudoer_id} = input.context.session

    with {:ok, _user_id} <- Sessions.take(jti),
         {:ok, token, _claims} <- Sessions.start(sudoer_id) do
      StrategyAction.signed_in(%User{id: sudoer_id}, token)
    end
  end
end
