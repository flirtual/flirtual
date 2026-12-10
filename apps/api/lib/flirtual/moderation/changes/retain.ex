defmodule Flirtual.Moderation.Changes.Retain do
  @moduledoc """
  Keeps a user's account until the date in the `until` argument, recording it as an
  `account_retained` event in place of any earlier one; without the option, releases it,
  revoking that event. An action whose argument is empty retains nothing.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.Moderation.Event

  @impl true
  def change(changeset, options, context) do
    if argument = options[:until] do
      case Ash.Changeset.get_argument(changeset, argument) do
        nil -> changeset
        until -> retain(changeset, DateTime.truncate(until, :second), context)
      end
    else
      retain(changeset, nil, context)
    end
  end

  defp retain(changeset, until, context) do
    moderator_id = context.actor && context.actor.id

    changeset
    |> Ash.Changeset.force_change_attribute(:retained_until, until)
    |> Ash.Changeset.after_action(fn _changeset, standing ->
      with :ok <- revoke(standing.id, moderator_id),
           {:ok, _} <- record(standing.id, until, moderator_id),
           do: {:ok, standing}
    end)
  end

  defp revoke(user_id, moderator_id) do
    Event
    |> Ash.Query.filter(user_id == ^user_id and type == :account_retained and is_nil(revoked_at))
    |> Ash.bulk_update(:revoke, %{revoker_id: moderator_id},
      authorize?: false,
      strategy: [:atomic, :stream],
      return_errors?: true
    )
    |> case do
      %Ash.BulkResult{status: :success} -> :ok
      %Ash.BulkResult{errors: errors} -> {:error, errors}
    end
  end

  defp record(_user_id, nil, _moderator_id), do: {:ok, nil}

  defp record(user_id, until, moderator_id) do
    Ash.create(
      Event,
      %{
        type: :account_retained,
        user_id: user_id,
        moderator_id: moderator_id,
        details: %{until: DateTime.to_iso8601(until)}
      },
      action: :record,
      authorize?: false
    )
  end
end
