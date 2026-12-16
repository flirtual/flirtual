defmodule Flirtual.Connections.Connection.FlagDuplicate do
  @moduledoc """
  On `:transfer`, flags the actor as a possible duplicate of the account's previous holder, once
  per account, and tells moderators.
  """
  use Ash.Resource.Change

  alias Flirtual.Connections.Providers
  alias Flirtual.{Accounts, Discord, Moderation}
  alias Flirtual.Accounts.User

  @impl true
  def change(changeset, _options, %{actor: %Flirtual.Accounts.User{id: actor_id}}) do
    previous_id = changeset.data.user_id

    Ash.Changeset.after_action(changeset, fn _changeset, connection ->
      flag(
        Accounts.get_user!(actor_id, authorize?: false),
        Accounts.get_user!(previous_id, authorize?: false),
        connection
      )

      {:ok, connection}
    end)
  end

  defp flag(actor, previous, connection) do
    details = %{
      type: "connection",
      provider: to_string(connection.type),
      text: "#{connection.display_name || connection.uid} (#{connection.uid})",
      duplicate_user_ids: [previous.id]
    }

    unless Moderation.flag_repeated!(
             actor.id,
             :flagged_duplicate,
             Map.take(details, [:type, :provider, :text])
           ) do
      Moderation.record_event(:flagged_duplicate, %{user_id: actor.id, details: details})

      Discord.deliver_webhook(:flagged_duplicate,
        user: actor,
        duplicates: [User.url(previous)],
        type: "#{Providers.name!(connection.type)} (connection updated)",
        text: details.text
      )
    end
  end
end
