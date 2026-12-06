defmodule Flirtual.Accounts.Changes.CheckSlug do
  @moduledoc """
  Checks a new `slug` against moderation's flagged words and the hashes of banned users' names,
  once the transaction commits, since a hit may notify Discord.
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    if Ash.Changeset.changing_attribute?(changeset, :slug) do
      Ash.Changeset.after_transaction(changeset, fn
        _changeset, {:ok, user} ->
          with :ok <- Flirtual.Flag.check_flags(user.id, user.slug),
               :ok <- Flirtual.Hash.check_hash(user.id, "username", user.slug),
               do: {:ok, user}

        _changeset, error ->
          error
      end)
    else
      changeset
    end
  end
end
