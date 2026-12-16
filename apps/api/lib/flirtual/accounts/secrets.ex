defmodule Flirtual.Accounts.Secrets do
  @moduledoc """
  The key tokens are signed with, derived from the endpoint's `secret_key_base` so a
  deployment has no second secret to provision, and the relying party passkeys belong to.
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

  # The relying party passkeys are made for, as Wax is configured (`config :wax_`).
  def secret_for([:authentication, :strategies, :passkey, :rp_id], _resource, _options, _context),
    do: {:ok, Application.fetch_env!(:wax_, :rp_id)}

  def secret_for(
        [:authentication, :strategies, :passkey, :origin],
        _resource,
        _options,
        _context
      ),
      do: {:ok, Application.fetch_env!(:wax_, :origin)}

  def secret_for(
        [:authentication, :strategies, :passkey, :rp_name],
        _resource,
        _options,
        _context
      ),
      do: {:ok, Flirtual.Brand.name()}
end
