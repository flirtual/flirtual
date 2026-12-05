defmodule Flirtual.Accounts.Changes.HashPassword do
  @moduledoc "Stores the hash of the `password` argument (`PasswordHash`), never the password itself."
  use Ash.Resource.Change

  alias Flirtual.Accounts.PasswordHash

  @impl true
  def change(changeset, _options, _context) do
    case Ash.Changeset.get_argument(changeset, :password) do
      nil ->
        changeset

      password ->
        {:ok, hash} = PasswordHash.hash(password)
        Ash.Changeset.change_attribute(changeset, :password_hash, hash)
    end
  end
end
