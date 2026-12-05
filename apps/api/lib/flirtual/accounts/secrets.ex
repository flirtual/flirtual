defmodule Flirtual.Accounts.Secrets do
  @moduledoc """
  The key tokens are signed with, derived from the endpoint's `secret_key_base` so a
  deployment has no second secret to provision.
  """
  use AshAuthentication.Secret

  alias FlirtualWeb.Endpoint
  alias Plug.Crypto.KeyGenerator

  @impl true
  def secret_for([:authentication, :tokens, :signing_secret], _resource, _options, _context) do
    Endpoint.config(:secret_key_base)
    |> KeyGenerator.generate("authentication tokens")
    |> Base.encode64()
    |> then(&{:ok, &1})
  end
end
