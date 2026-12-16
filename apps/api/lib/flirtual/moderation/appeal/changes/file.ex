defmodule Flirtual.Moderation.Appeal.Changes.File do
  @moduledoc """
  Ties an appeal to the ban it appeals, refusing a second appeal of the same ban, and records
  the `appealed` event moderators see in the Mod Queue.
  """
  use Ash.Resource.Change

  alias Flirtual.Moderation
  alias Flirtual.Moderation.{Appeal, Event}
  alias Flirtual.Moderation.Errors.AlreadyAppealed

  @impl true
  def change(changeset, _options, context) do
    ban = Moderation.get_active_event!(context.actor.id, :banned, authorize?: false)
    ban_id = ban && ban.id

    changeset
    |> Ash.Changeset.change_attribute(:ban_id, ban_id)
    |> Ash.Changeset.before_action(fn changeset ->
      if Appeal.appealed?(context.actor.id, ban_id),
        do: Ash.Changeset.add_error(changeset, AlreadyAppealed.exception([])),
        else: changeset
    end)
    |> Ash.Changeset.after_action(fn _changeset, appeal ->
      with {:ok, _} <-
             Ash.create(
               Event,
               %{
                 type: :appealed,
                 user_id: appeal.user_id,
                 message: appeal.message,
                 details: %{ban_id: ban_id, appeal_id: appeal.id}
               },
               action: :record,
               authorize?: false
             ),
           do: {:ok, appeal}
    end)
  end
end
