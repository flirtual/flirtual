defmodule Flirtual.Moderation.Report.AfterFiling do
  @moduledoc """
  Blocks the reported user for the reporter, and hides the reported user once a second person
  has reported them and neither report is reviewed yet.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.Accounts
  alias Flirtual.Matchmaking.Block
  alias Flirtual.Moderation.{Report, Standing}

  @shadowban_at_reporters 2

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, report ->
      with :ok <- block(report),
           :ok <- maybe_shadowban(report.target_id) do
        {:ok, report}
      end
    end)
  end

  defp block(%Report{user_id: user_id, target_id: target_id}) do
    if Block
       |> Ash.Query.filter(profile_id == ^user_id and target_id == ^target_id)
       |> Ash.exists?(authorize?: false) do
      :ok
    else
      reporter = Accounts.get_actor!(user_id)

      with {:ok, _} <- Flirtual.Matchmaking.block_reported(target_id, actor: reporter), do: :ok
    end
  end

  defp maybe_shadowban(target_id) do
    reporters =
      Report
      |> Ash.Query.filter(target_id == ^target_id and status == :open)
      |> Ash.Query.select([:user_id])
      |> Ash.read!(authorize?: false)
      |> Enum.map(& &1.user_id)
      |> Enum.uniq()

    if length(reporters) >= @shadowban_at_reporters do
      with {:ok, _} <-
             Standing
             |> Ash.get!(target_id, authorize?: false)
             |> Ash.Changeset.for_update(:auto_shadowban, %{}, authorize?: false)
             |> Ash.update(),
           do: :ok
    else
      :ok
    end
  end
end
