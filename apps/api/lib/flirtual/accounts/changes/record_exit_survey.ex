defmodule Flirtual.Accounts.Changes.RecordExitSurvey do
  @moduledoc """
  Records why someone deleted their own account, from the `reason` and `comment` arguments,
  with their age and genders when they share analytics, and tells the admins.
  """
  use Ash.Resource.Change

  alias Flirtual.{Discord, Moderation}
  alias Flirtual.Data.DeleteReason

  import Flirtual.Utilities, only: [get_years_since: 1]

  @impl true
  def change(changeset, _options, _context) do
    # Read before the row goes: the survey describes who it was.
    user =
      Ash.load!(changeset.data, [preferences: :privacy, profile: :preferences], authorize?: false)

    Ash.Changeset.after_action(changeset, fn changeset, record ->
      reason = DeleteReason.get(Ash.Changeset.get_argument(changeset, :reason))
      comment = Ash.Changeset.get_argument(changeset, :comment) || ""

      with {:ok, _} <-
             Moderation.record_event(:exit_survey, %{
               reason_id: reason.id,
               message: comment,
               details: details(user)
             }),
           :ok <-
             Discord.deliver_webhook(:exit_survey, user: user, reason: reason, comment: comment),
           do: {:ok, record}
    end)
  end

  defp details(user) do
    if user.preferences.privacy.analytics do
      %{
        age: get_years_since(user.born_at),
        gender_ids: Enum.map(user.profile.genders, & &1.id),
        looking_for_ids: Enum.map(user.profile.preferences.genders, & &1.id)
      }
    else
      %{}
    end
  end
end
