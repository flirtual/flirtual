defmodule Flirtual.Accounts.Passkey.Register do
  @moduledoc """
  Verifies a registration ceremony's answer against the challenge the actor was issued, and
  fills in the credential it created.
  """
  use Ash.Resource.Change

  alias Ash.Changeset
  alias Flirtual.Accounts.PasskeyChallenge
  alias Flirtual.Errors.InvalidInput

  @impl true
  def change(changeset, _options, context) do
    Changeset.before_action(changeset, fn changeset ->
      with {:ok, challenge} <-
             PasskeyChallenge.redeem(
               Changeset.get_argument(changeset, :challenge),
               :registration,
               context.actor.id
             ),
           {:ok, attestation_object} <- decode(changeset, :attestation_object),
           {:ok, client_data_json} <- decode(changeset, :client_data_json),
           {:ok, {authenticator_data, _attestation}} <-
             registered(attestation_object, client_data_json, challenge) do
        credential = authenticator_data.attested_credential_data

        Changeset.force_change_attributes(changeset,
          credential_id: credential.credential_id,
          public_key: credential.credential_public_key,
          sign_count: authenticator_data.sign_count,
          aaguid: Ecto.UUID.load!(credential.aaguid)
        )
      else
        {:error, error} -> Changeset.add_error(changeset, error)
      end
    end)
  end

  defp decode(changeset, argument) do
    case Base.url_decode64(Changeset.get_argument(changeset, argument), padding: false) do
      {:ok, bytes} -> {:ok, bytes}
      :error -> {:error, InvalidInput.exception(field: argument, code: :invalid_encoding)}
    end
  end

  defp registered(attestation_object, client_data_json, challenge) do
    with {:error, _reason} <- Wax.register(attestation_object, client_data_json, challenge),
         do: {:error, InvalidInput.exception(field: :attestation_object, code: :invalid_passkey)}
  end
end
