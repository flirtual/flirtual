defmodule Flirtual.Billing.Webhooks.Authorization do
  @moduledoc """
  Chargebee and RevenueCat sign nothing: each sends a shared secret in the `authorization`
  header, Chargebee as HTTP Basic and RevenueCat as a bearer token.
  """
  alias AshHooks.Provider.Signature

  @doc """
  Whether the `authorization` header, which the plug passes as the signature, carries one of
  `secrets` under `scheme`, compared in constant time.
  """
  def verify(%{signature: value}, scheme, secrets) do
    with value when is_binary(value) <- value,
         [given_scheme, token] <- String.split(value, " ", parts: 2),
         true <- String.downcase(given_scheme) == scheme,
         true <- Enum.any?(List.wrap(secrets), &(Signature.compare(&1, token) == :ok)) do
      :ok
    else
      _ -> {:error, :invalid_signature}
    end
  end
end
