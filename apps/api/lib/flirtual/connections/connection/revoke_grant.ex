defmodule Flirtual.Connections.Connection.RevokeGrant do
  @moduledoc """
  Runs `:revoke_grant`: decrypts a removed connection's tokens and asks its provider to revoke the
  grant, so the person no longer sees Flirtual among their authorized apps.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Connections.{Connection, Providers}

  @impl true
  def run(input, _options, _context) do
    %{type: type} = signal = input.arguments.signal

    # The row is gone; a record holding its ciphertexts decrypts them as stored ones would.
    removed = %Connection{
      type: type,
      encrypted_access_token: signal.encrypted_access_token,
      encrypted_refresh_token: signal.encrypted_refresh_token
    }

    with {:ok, tokens} <-
           Ash.load(removed, [:access_token, :refresh_token],
             authorize?: false,
             reuse_values?: true
           ) do
      Providers.module!(type).revoke(Map.take(tokens, [:access_token, :refresh_token]))
    end
  end
end
