defmodule Flirtual.Accounts.EmailAddress do
  @moduledoc "Whether a string is an email address we can send to."

  @doc "Whether an address has a local part and a valid domain, in at most 254 codepoints."
  def valid?(address) when is_binary(address) do
    String.match?(address, ~r/^[^\s]+@[^\s]+$/) and length(String.codepoints(address)) <= 254 and
      validate_idn(address) == :ok
  end

  @doc "Whether the address's domain encodes as an internationalized domain name."
  def validate_idn(address) when is_binary(address) do
    case String.split(address, "@") do
      [_, domain] ->
        try do
          _ = :idna.encode(String.to_charlist(domain))
          :ok
        catch
          _kind, reason -> {:error, {:idna, reason}}
        end

      _ ->
        {:error, {:idna, :invalid_address}}
    end
  end
end
