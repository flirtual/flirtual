defmodule Flirtual.Moderation.AgeVerification.Refresh do
  @moduledoc """
  Brings a Yoti check up to date: asks Yoti for its result before the transaction, moves the
  check to the status Yoti gives, and emits `:age_verification_passed` when it passed.
  """
  use Ash.Resource.Change

  alias Flirtual.Moderation.AgeVerification
  alias Flirtual.Moderation.AgeVerification.Start
  alias Flirtual.Moderation.Signals
  alias Flirtual.Yoti

  @yoti_statuses %{
    "pending" => :pending,
    "in_progress" => :in_progress,
    "complete" => :complete,
    "fail" => :fail,
    "error" => :error,
    "cancelled" => :cancelled,
    "canceled" => :cancelled,
    "expired" => :expired
  }

  @impl true
  def change(changeset, _options, _context) do
    changeset
    |> Ash.Changeset.before_transaction(fn changeset ->
      %{session_id: session_id} = changeset.data

      with true <- is_binary(session_id),
           {:ok, result} <- Yoti.get_session_result(session_id) do
        apply_result(changeset, result)
      else
        _ ->
          Ash.Changeset.add_error(
            changeset,
            Flirtual.Moderation.Errors.AgeVerificationUnavailable.exception([])
          )
      end
    end)
    |> Ash.Changeset.after_action(fn changeset, verification ->
      if changeset.context[:age_verification_passed?] do
        with :ok <-
               Ash.Signals.emit(changeset, Signals, :age_verification_passed, %{
                 age_verification_id: verification.id,
                 user_id: verification.user_id
               }),
             do: {:ok, verification}
      else
        {:ok, verification}
      end
    end)
  end

  defp apply_result(changeset, result) do
    status = normalize_status(result["status"])
    session_id = changeset.data.session_id

    changeset
    |> AshStateMachine.transition_state(status)
    |> Ash.Changeset.force_change_attributes(%{
      method: result["method"],
      age_lower: if(status == :complete, do: result["age"]),
      evidence_id: result["evidence_id"],
      expires_at: Start.parse_datetime(result["expires_at"]),
      completed_at: if(status in [:complete, :fail], do: Flirtual.Moderation.Standing.now()),
      error_code: if(status in [:error, :fail], do: error_code(session_id))
    })
    |> Ash.Changeset.set_context(%{
      age_verification_passed?: status == :complete and threshold_met?(result)
    })
  end

  defp threshold_met?(%{"type" => "OVER"} = result) do
    case result["age"] do
      age when is_integer(age) -> age >= AgeVerification.threshold()
      _ -> true
    end
  end

  defp threshold_met?(_), do: false

  defp error_code(session_id) do
    case Yoti.get_session_report(session_id) do
      {:ok, %{"error_code" => code}} when is_binary(code) and code != "" -> code
      _ -> nil
    end
  end

  defp normalize_status(status) when is_binary(status),
    do: Map.get(@yoti_statuses, String.downcase(status), :unknown)

  defp normalize_status(_), do: :unknown

  defmodule OnRead do
    @moduledoc "Refreshes an unfinished Yoti check as it is read."
    use Ash.Resource.Preparation

    @impl true
    def prepare(query, _options, _context) do
      Ash.Query.after_action(query, fn _query, verifications ->
        {:ok, Enum.map(verifications, &refresh/1)}
      end)
    end

    defp refresh(%AgeVerification{status: status, session_id: session_id} = verification)
         when is_binary(session_id) do
      if status in AgeVerification.unfinished() do
        case Ash.update(verification, %{}, action: :refresh, authorize?: false) do
          {:ok, verification} -> verification
          {:error, _} -> verification
        end
      else
        verification
      end
    end

    defp refresh(verification), do: verification
  end
end
