defmodule Flirtual.Accounts.Changes.SendEmail do
  @moduledoc """
  Enqueues an email to the user once their change is written: `:confirm_email` asks them to
  confirm their address, `:email_changed` tells them it was confirmed, and `:password_changed`
  tells them their password changed. The job is
  inserted in the action's transaction, so nothing is sent for a change that rolls back.
  """
  use Ash.Resource.Change

  alias Flirtual.Users

  @emails [:confirm_email, :email_changed, :password_changed]

  @impl true
  def init(options) do
    if options[:email] in @emails,
      do: {:ok, options},
      else: {:error, "email must be one of #{inspect(@emails)}"}
  end

  @impl true
  def change(changeset, options, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, record ->
      with {:ok, _} <- deliver(options[:email], Users.get(record.id)), do: {:ok, record}
    end)
  end

  defp deliver(:confirm_email, user), do: Users.deliver_email_confirmation(user)
  defp deliver(:email_changed, user), do: Flirtual.User.Email.deliver(user, :email_changed)
  defp deliver(:password_changed, user), do: Flirtual.User.Email.deliver(user, :password_changed)
end
