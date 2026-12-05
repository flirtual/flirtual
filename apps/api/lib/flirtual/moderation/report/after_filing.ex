defmodule Flirtual.Moderation.Report.AfterFiling do
  @moduledoc """
  Blocks the reported user for the reporter, and hides the reported user once a second person
  has reported them and neither report is reviewed yet.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.{Repo, User}
  alias Flirtual.Moderation.{Report, Standing}
  alias Flirtual.User.Profile.Block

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
    if Block.exists?(user_id: user_id, target_id: target_id) do
      :ok
    else
      with {:ok, _} <- Block.create(user: Repo.get!(User, user_id), target: %User{id: target_id}),
           do: :ok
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
