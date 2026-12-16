defmodule Flirtual.Accounts.Passkey.RegistrationOptions do
  @moduledoc """
  The options for the actor to create a passkey with, as WebAuthn's
  `PublicKeyCredentialCreationOptionsJSON`, and the challenge token to answer with.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Accounts.{Passkey, PasskeyChallenge}
  alias Flirtual.Accounts.User

  @impl true
  def run(_input, _options, %{actor: %User{} = user}) do
    strategy = PasskeyChallenge.strategy()

    %{profile: profile} = Ash.load!(user, :profile, authorize?: false)
    slug = profile && profile.slug

    with {:ok, challenge, token} <- PasskeyChallenge.issue(:registration, user.id),
         {:ok, passkeys} <- Ash.read(Passkey, actor: user) do
      {:ok,
       %{
         "challenge" => token,
         "options" => %{
           "challenge" => encode(challenge.bytes),
           "rp" => %{"id" => challenge.rp_id, "name" => Flirtual.Brand.name()},
           "user" => %{
             "id" => encode(user.id),
             "name" => user.email || user.phone_number || slug,
             "displayName" => (profile && profile.display_name) || slug
           },
           "pubKeyCredParams" => [
             %{"alg" => -7, "type" => "public-key"},
             %{"alg" => -257, "type" => "public-key"}
           ],
           "excludeCredentials" =>
             Enum.map(passkeys, &%{"id" => encode(&1.credential_id), "type" => "public-key"}),
           "authenticatorSelection" => %{
             "residentKey" => to_string(strategy.resident_key),
             "requireResidentKey" => strategy.resident_key == :required,
             "userVerification" => strategy.user_verification
           },
           "attestation" => strategy.attestation,
           "timeout" => strategy.timeout
         }
       }}
    end
  end

  defp encode(bytes), do: Base.url_encode64(bytes, padding: false)
end
