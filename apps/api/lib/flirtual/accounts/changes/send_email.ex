defmodule Flirtual.Accounts.Changes.SendEmail do
  @moduledoc """
  Enqueues an email to the user once their change is written: `:confirm_email` asks them to
  confirm their address, `:password_changed` tells them their password changed. The job is
  inserted in the action's transaction, so nothing is sent for a change that rolls back.
  """
  use Ash.Resource.Change

  alias Flirtual.Users

  @impl true
  def init(options) do
    if options[:email] in [:confirm_email, :password_changed],
      do: {:ok, options},
      else: {:error, "email must be :confirm_email or :password_changed"}
  end

  @impl true
  def change(changeset, options, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, record ->
      with {:ok, _} <- deliver(options[:email], Users.get(record.id)), do: {:ok, record}
    end)
  end

  defp deliver(:confirm_email, user), do: Users.deliver_email_confirmation(user)
  defp deliver(:password_changed, user), do: Flirtual.User.Email.deliver(user, :password_changed)
end
