defmodule Flirtual.Moderation.Changes.ReviewReportsSilently do
  @moduledoc "A ban marks the open reports against the user reviewed, without telling anyone."
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.Moderation.Report

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, standing ->
      Report
      |> Ash.Query.filter(target_id == ^standing.id and status == :open)
      |> Ash.bulk_update(:review_silently, %{},
        authorize?: false,
        strategy: [:atomic, :stream],
        return_errors?: true
      )
      |> case do
        %Ash.BulkResult{status: :success} -> {:ok, standing}
        %Ash.BulkResult{errors: errors} -> {:error, errors}
      end
    end)
  end
end
