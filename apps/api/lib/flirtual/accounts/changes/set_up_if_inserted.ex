defmodule Flirtual.Accounts.Changes.SetUpIfInserted do
  @moduledoc """
  Phone sign-in's set-up: it upserts, making the account on first use and signing in to it after,
  and an upsert can't create related rows only when it inserts. So once it has run, an account
  it just inserted, which has the id the changeset generated rather than an older one, is set up
  with `User :set_up`.
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn changeset, user ->
      if user.id == Ash.Changeset.get_attribute(changeset, :id),
        do: Ash.update(user, %{}, action: :set_up, authorize?: false),
        else: {:ok, user}
    end)
  end
end
