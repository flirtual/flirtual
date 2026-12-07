defmodule Flirtual.Accounts.Changes.BanOrFlagUnderage do
  @moduledoc """
  Acts on a new `born_at` once it's saved: someone it makes under 18 is banned until they verify
  their age, and the action answers `banned_underage`; someone who was under 18 when they signed
  up is flagged to moderators, once.
  """
  use Ash.Resource.Change

  alias Flirtual.{Discord, Moderation}
  alias Flirtual.Moderation.Errors.BannedUnderage

  @impl true
  def change(changeset, _options, context) do
    if Ash.Changeset.changing_attribute?(changeset, :born_at) do
      previous_born_at = changeset.data.born_at

      Ash.Changeset.after_transaction(changeset, fn
        _changeset, {:ok, %{born_at: %Date{} = born_at} = user} ->
          if Flirtual.Accounts.Validations.BornAt.underage?(born_at) == true,
            do: ban(user, context.actor),
            else: flag(user, previous_born_at, born_at)

        _changeset, result ->
          result
      end)
    else
      changeset
    end
  end

  defp ban(user, actor) do
    # Read as the system: the state machine needs `moderation_status`, which the user can't see.
    with {:ok, standing} <- Moderation.get_standing(user.id, authorize?: false),
         {:ok, _} <- Moderation.ban_underage(standing, %{source: "date_of_birth"}, actor: actor),
         do: {:error, BannedUnderage.exception([])}
  end

  defp flag(user, previous_born_at, born_at) do
    turns_18 =
      DateTime.new!(
        Flirtual.Utilities.skip_invalid_leap_day(born_at.year + 18, born_at.month, born_at.day),
        ~T[00:00:00]
      )

    if DateTime.after?(turns_18, user.created_at) and
         not Moderation.flag_repeated!(user.id, :flagged_registered_underage, %{born_at: born_at}) do
      {:ok, _} =
        Moderation.record_event(:flagged_registered_underage, %{
          user_id: user.id,
          details: %{previous_born_at: previous_born_at, born_at: born_at}
        })

      Discord.deliver_webhook(:flagged_registered_underage,
        user: user,
        previous_born_at: previous_born_at,
        born_at: born_at,
        created_at: user.created_at
      )
    end

    {:ok, user}
  end
end
