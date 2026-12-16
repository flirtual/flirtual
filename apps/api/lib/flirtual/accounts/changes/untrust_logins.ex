defmodule Flirtual.Accounts.Changes.UntrustLogins do
  @moduledoc """
  Forgets the devices the user had signed in from, so each asks for a code again
  (`Flirtual.Accounts.Login`), and clears their code limits. For a password reset, which may be
  shutting someone else out.
  """
  use Ash.Resource.Change

  alias Flirtual.Accounts.Actions.SignInWithPassword

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, record ->
      SignInWithPassword.untrust(record.id)
      ExRated.delete_bucket("verify:#{record.id}")
      ExRated.delete_bucket("send_verification:#{record.id}")
      {:ok, record}
    end)
  end
end
