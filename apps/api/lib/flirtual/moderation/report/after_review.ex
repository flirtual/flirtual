defmodule Flirtual.Moderation.Report.AfterReview do
  @moduledoc """
  Lifts an automatic shadowban once fewer than two reports against the user are still open,
  and emits `:report_reviewed`, saying whether it did.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.Moderation.{Report, Signals, Standing}

  @lift_below_open 2

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn changeset, report ->
      with {:ok, lifted?} <- maybe_lift_shadowban(report.target_id),
           :ok <-
             Ash.Signals.emit(changeset, Signals, :report_reviewed, %{
               report_id: report.id,
               lifted_shadowban: lifted?
             }) do
        {:ok, report}
      end
    end)
  end

  defp maybe_lift_shadowban(nil), do: {:ok, false}

  defp maybe_lift_shadowban(target_id) do
    open =
      Report
      |> Ash.Query.filter(target_id == ^target_id and status == :open)
      |> Ash.count!(authorize?: false)

    case open < @lift_below_open && Ash.get(Standing, target_id, authorize?: false) do
      {:ok, %Standing{auto_shadowbanned_at: at} = standing} when not is_nil(at) ->
        with {:ok, _} <-
               standing
               |> Ash.Changeset.for_update(:lift_auto_shadowban, %{}, authorize?: false)
               |> Ash.update(),
             do: {:ok, true}

      _ ->
        {:ok, false}
    end
  end
end
