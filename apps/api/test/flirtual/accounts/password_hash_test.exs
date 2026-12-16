defmodule Flirtual.Accounts.PasswordHashTest do
  @moduledoc """
  A sign-in stores a bcrypt password again as Argon2id (`Accounts.rehash_password`); signing in
  with one is in `FlirtualWeb.PasswordLoginTest`.
  """
  use ExUnit.Case, async: false

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Accounts, Repo}
  alias Flirtual.Accounts.PasswordHash
  alias Flirtual.Test.Accounts, as: Fixtures

  @password "correct horse battery staple"

  setup do
    :ok = Sandbox.checkout(Repo)
    :ok
  end

  # Catches: a sign-in that read the old hash overwriting a password changed since.
  test "a rehash doesn't undo a password changed since the sign-in read it" do
    read = Fixtures.user!(password_hash: Bcrypt.hash_pwd_salt(@password))
    {:ok, changed} = PasswordHash.hash("the new password")
    Ash.Seed.update!(read, %{password_hash: changed})

    assert {:error, _} = Accounts.rehash_password(read, @password)
    assert Accounts.get_user!(read.id, authorize?: false).password_hash == changed
  end
end
