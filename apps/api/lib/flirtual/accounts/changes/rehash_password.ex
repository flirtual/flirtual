defmodule Flirtual.Accounts.Changes.RehashPassword do
  @moduledoc """
  Stores the `password` argument, verified at sign-in, again as Argon2id. It writes only while
  the stored hash is still the one that verified it, so a password changed meanwhile stays.
  """
  use Ash.Resource.Change

  alias Flirtual.Accounts.PasswordHash

  @impl true
  def change(changeset, _options, _context) do
    stored = changeset.data.password_hash
    {:ok, hash} = PasswordHash.hash(Ash.Changeset.get_argument(changeset, :password))

    changeset
    |> Ash.Changeset.filter(expr(password_hash == ^stored))
    |> Ash.Changeset.force_change_attribute(:password_hash, hash)
  end
end
