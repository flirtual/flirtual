defmodule Flirtual.Moderation.AgeVerification.Start do
  @moduledoc """
  Opens the Yoti session for a new check once its row is committed, and records the session,
  or `error` when Yoti refuses.
  """
  use Ash.Resource.Change

  alias Flirtual.Moderation.Errors.AgeVerificationUnavailable
  alias Flirtual.Yoti

  @electronic_id_sub_methods %{"SE" => "SWEDISH_BANK_ID", "FI" => "FTN", "DK" => "MIT_ID"}

  @impl true
  def change(changeset, _options, _context) do
    if Yoti.configured?() do
      changeset
      |> Ash.Changeset.change_attribute(:region, changeset.context[:region])
      |> Ash.Changeset.after_transaction(fn
        changeset, {:ok, verification} -> open(changeset, verification)
        _changeset, error -> error
      end)
    else
      Ash.Changeset.add_error(changeset, AgeVerificationUnavailable.exception([]))
    end
  end

  defp open(changeset, verification) do
    methods = Ash.Changeset.get_argument(changeset, :methods)

    case verification |> body(methods) |> Yoti.create_session() do
      {:ok, %{id: session_id, expires_at: expires_at}} ->
        verification
        |> Ash.Changeset.for_update(:update, %{}, authorize?: false)
        |> Ash.Changeset.force_change_attributes(%{
          session_id: session_id,
          expires_at: parse_datetime(expires_at)
        })
        |> Ash.update()

      {:error, _} ->
        Ash.update(verification, %{}, action: :fail_to_start, authorize?: false)
        {:error, AgeVerificationUnavailable.exception([])}
    end
  end

  defp body(verification, :recommended) do
    verification
    |> base_body()
    |> Map.put(:doc_scan, %{
      allowed: true,
      threshold: verification.threshold,
      authenticity: "AUTO",
      level: "ACTIVE",
      retry_limit: 3
    })
    |> put_electronic_id(
      @electronic_id_sub_methods
      |> Map.get(country(verification.region))
      |> List.wrap()
    )
    |> put_la_wallet(verification.region, verification.threshold)
  end

  defp body(verification, :alternative) do
    verification
    |> base_body()
    |> Map.merge(%{
      digital_id: %{
        allowed: true,
        threshold: verification.threshold,
        age_estimation_allowed: false,
        retry_limit: 3
      },
      double_blind: true,
      la_wallet: %{allowed: true, threshold: verification.threshold},
      yoti_key: %{allowed: true, authentication: true}
    })
    |> put_electronic_id(Map.values(@electronic_id_sub_methods))
  end

  defp base_body(verification) do
    %{
      type: "OVER",
      ttl: 900,
      reference_id: verification.id,
      callback: %{auto: false, url: frontend_url("/verify-age")},
      cancel_url: frontend_url("/verify-age"),
      notification_url: notification_url(),
      retry_enabled: true,
      resume_enabled: true,
      synchronous_checks: true
    }
  end

  defp put_electronic_id(body, []), do: body

  defp put_electronic_id(body, sub_methods) do
    Map.put(body, :electronic_id, %{
      allowed: true,
      threshold: Flirtual.Moderation.AgeVerification.threshold(),
      sub_methods: sub_methods
    })
  end

  defp put_la_wallet(body, "Louisiana, US", threshold),
    do: Map.put(body, :la_wallet, %{allowed: true, threshold: threshold})

  defp put_la_wallet(body, _, _), do: body

  defp country(region) when is_binary(region), do: region |> String.split(", ") |> List.last()
  defp country(_), do: nil

  defp frontend_url(pathname),
    do:
      Application.fetch_env!(:flirtual, :frontend_origin)
      |> URI.merge(pathname)
      |> URI.to_string()

  defp notification_url,
    do:
      Application.fetch_env!(:flirtual, :origin)
      |> URI.merge("/v1/age-verification/notification")
      |> URI.to_string()

  @doc false
  def parse_datetime(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, value, _} -> DateTime.truncate(value, :second)
      _ -> nil
    end
  end

  def parse_datetime(_), do: nil
end
