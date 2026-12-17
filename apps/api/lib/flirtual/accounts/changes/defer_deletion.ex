defmodule Flirtual.Accounts.Changes.DeferDeletion do
  @moduledoc """
  Deletes a retained account as far as anyone can tell, in the action's transaction: marks it
  deleted and deactivated, sets its email and phone number aside for a new account to use,
  ends its sessions, and revokes its connections' grants, keeping the connections. Search drops
  it on `user_changed`; `DeleteFromServices` deletes its Listmonk subscriber, cancels its
  subscriptions and takes its email and push tokens off its TalkJS user.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.Accounts.Sessions
  alias Flirtual.Connections.Connection

  @impl true
  def change(changeset, _options, _context) do
    user = changeset.data
    now = DateTime.utc_now(:second)

    changeset
    |> Ash.Changeset.force_change_attributes(%{
      deleted_at: now,
      deactivated_at: user.deactivated_at || now
    })
    |> set_aside(:email, :previous_email, user.email, &retained_email(user, &1))
    |> set_aside(:phone_number, :previous_phone_number, user.phone_number, fn _ -> nil end)
    |> Ash.Changeset.after_action(fn _changeset, user ->
      revoke_connections(user.id)
      Sessions.finish_others(user.id)
      {:ok, user}
    end)
  end

  defp set_aside(changeset, _field, _previous, nil, _replacement), do: changeset

  defp set_aside(changeset, field, previous, value, replacement) do
    Ash.Changeset.force_change_attributes(changeset, %{
      field => replacement.(value),
      previous => value
    })
  end

  # Unique to the account, so the address is free for a new one, and never deliverable.
  defp retained_email(user, email),
    do: "#{String.replace(email, "@", "_")}+#{user.id}@retained.test"

  defp revoke_connections(user_id) do
    %Ash.BulkResult{status: :success} =
      Connection
      |> Ash.Query.filter(user_id == ^user_id)
      |> Ash.bulk_update!(:revoke, %{}, authorize?: false, strategy: [:atomic, :stream])

    :ok
  end
end
