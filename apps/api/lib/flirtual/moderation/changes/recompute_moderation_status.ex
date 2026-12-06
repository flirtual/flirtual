defmodule Flirtual.Moderation.Changes.RecomputeModerationStatus do
  @moduledoc """
  Moves a standing to the status its bans and shadowbans now call for, and recomputes whether
  the user is visible to others.
  """
  use Ash.Resource.Change

  @shadowbans [:auto_shadowbanned_at, :indef_shadowbanned_at, :warn_shadowbanned_at]

  @impl true
  def change(changeset, _options, context) do
    changeset
    |> AshStateMachine.transition_state(status(changeset))
    |> Flirtual.Changes.RecomputeVisibility.change([owner: :id], context)
  end

  @doc "The status a standing's bans and shadowbans call for."
  def status(changeset) do
    cond do
      Ash.Changeset.get_attribute(changeset, :banned_at) -> :banned
      Enum.any?(@shadowbans, &Ash.Changeset.get_attribute(changeset, &1)) -> :shadowbanned
      true -> :active
    end
  end
end
