defmodule Flirtual.Accounts.Actions.PasskeySignInOptions do
  @moduledoc """
  The options for anyone to sign in with a passkey, as WebAuthn's
  `PublicKeyCredentialRequestOptionsJSON`: no credentials are listed, so the device offers the
  ones it holds. With the challenge token to answer with.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Accounts.PasskeyChallenge

  @impl true
  def run(_input, _options, _context) do
    strategy = PasskeyChallenge.strategy()

    with {:ok, challenge, token} <- PasskeyChallenge.issue(:authentication) do
      {:ok,
       %{
         "challenge" => token,
         "options" => %{
           "challenge" => Base.url_encode64(challenge.bytes, padding: false),
           "rpId" => challenge.rp_id,
           "allowCredentials" => [],
           "userVerification" => strategy.user_verification,
           "timeout" => strategy.timeout
         }
       }}
    end
  end
end
