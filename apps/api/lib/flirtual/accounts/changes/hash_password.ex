defmodule Flirtual.Accounts.Changes.HashPassword do
  @moduledoc "Stores the bcrypt hash of the `password` argument, never the password itself."
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    case Ash.Changeset.get_argument(changeset, :password) do
      nil ->
        changeset

      password ->
        Ash.Changeset.change_attribute(changeset, :password_hash, Bcrypt.hash_pwd_salt(password))
    end
  end
end
