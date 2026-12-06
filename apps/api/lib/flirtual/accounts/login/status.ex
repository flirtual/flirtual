defmodule Flirtual.Accounts.Login.Status do
  @moduledoc """
  How a sign-in went: `successful` ones mark where the account is trusted until a password
  reset or too many wrong guesses makes them `untrusted`; `unverified` ones wait on a code.
  """
  use Ash.Type.Enum, values: [:failed, :unverified, :successful, :untrusted]
end
