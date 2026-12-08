defmodule Flirtual.Moderation.AgeVerification.YotiProvider do
  @moduledoc """
  Verifies and handles Yoti's age verification notifications. Yoti signs the notification's
  JSON in its body: RSA-PSS with SHA-256 over the body's members, in order, without
  `signature` and `sequence_number`, and with all whitespace removed. The key is the
  notification public key from Yoti's hub (`YOTI_NOTIFICATION_PUBLIC_KEY`).
  """
  use AshHooks.Provider

  alias AshHooks.Provider.Event
  alias Flirtual.Moderation.AgeVerification

  @impl true
  def signature_source, do: :body

  @impl true
  def verify_signature(raw_body, _context, public_key) do
    with {:ok, %Jason.OrderedObject{values: values}} <-
           Jason.decode(raw_body, objects: :ordered_objects),
         {"signature", signature} when is_binary(signature) <-
           List.keyfind(values, "signature", 0),
         {:ok, signature} <- Base.decode64(signature),
         {:ok, payload} <- signed_payload(values),
         [entry] <- :public_key.pem_decode(public_key),
         {:RSAPublicKey, modulus, _} = key <- :public_key.pem_entry_decode(entry),
         true <-
           :public_key.verify(payload, :sha256, signature, key,
             rsa_padding: :rsa_pkcs1_pss_padding,
             rsa_pss_saltlen: byte_size(:binary.encode_unsigned(modulus)) - 32 - 2,
             rsa_mgf1_md: :sha256
           ) do
      :ok
    else
      _ -> {:error, :invalid_signature}
    end
  end

  defp signed_payload(values) do
    with {:ok, payload} <-
           values
           |> Enum.reject(fn {key, _} -> key in ["sequence_number", "signature"] end)
           |> Jason.OrderedObject.new()
           |> Jason.encode(),
         do: {:ok, String.replace(payload, ~r/\s/, "")}
  end

  @impl true
  defdelegate parse_event_type(payload), to: Event, as: :parse

  @impl true
  def handle_event(type, payload) do
    case find(payload) do
      %AgeVerification{status: status} = verification ->
        if status in AgeVerification.unfinished() do
          case Ash.update(verification, %{}, action: :refresh, authorize?: false) do
            {:ok, _} -> Event.build(type, payload)
            {:error, reason} -> {:error, :retry, reason}
          end
        else
          Event.build(type, payload)
        end

      nil ->
        Event.build(type, payload)
    end
  end

  defp find(payload) do
    with nil <- get(%{session_id: payload["session_key"]}) do
      get(payload["reference_id"])
    end
  end

  defp get(%{session_id: nil}), do: nil
  defp get(nil), do: nil

  defp get(id) do
    case Ash.get(AgeVerification, id, authorize?: false) do
      {:ok, verification} -> verification
      {:error, _} -> nil
    end
  end
end
