defmodule Flirtual.Accounts.PasswordHashTest do
  @moduledoc """
  Passwords move from bcrypt to Argon2id: old hashes still sign their users in, and a login
  stores the password again as Argon2id.
  """
  use ExUnit.Case, async: false

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Repo, User, Users}
  alias Flirtual.Test.Accounts, as: Fixtures

  @password "correct horse battery staple"

  setup do
    :ok = Sandbox.checkout(Repo)
    :ok
  end

  defp bcrypt_user!, do: Fixtures.user!(password_hash: Bcrypt.hash_pwd_salt(@password))
  defp stored_hash(user), do: Repo.get!(User, user.id).password_hash

  # Catches: bcrypt hashes no longer verified, locking out everyone who hasn't logged in since.
  test "a bcrypt password still logs its user in" do
    user = bcrypt_user!()

    assert %User{id: id} = Users.get_by_login_and_password(user.email, @password)
    assert id == user.id
  end

  # Catches: the login not storing the password again, or storing something it doesn't match.
  test "logging in with a bcrypt password stores it as Argon2id" do
    user = bcrypt_user!()
    Users.get_by_login_and_password(user.email, @password)

    assert "$argon2id$" <> _ = hash = stored_hash(user)
    assert %User{} = Users.get_by_login_and_password(user.email, @password)
    assert User.valid_password?(hash, @password)
  end

  # Catches: a wrong password accepted, or rehashed into the account.
  test "a wrong password neither logs in nor replaces the hash" do
    user = bcrypt_user!()
    hash = stored_hash(user)

    assert Users.get_by_login_and_password(user.email, "not the password") == nil
    assert stored_hash(user) == hash
  end

  # Catches: a login that read the old hash overwriting a password changed since.
  test "a rehash doesn't undo a password changed since the login read it" do
    user = bcrypt_user!()
    {:ok, _} = User.update_password(Repo.get!(User, user.id), "the new password")

    User.rehash_password(user, @password)

    assert User.valid_password?(stored_hash(user), "the new password")
  end

  # Catches: new passwords still hashed with bcrypt.
  test "a new password is stored as Argon2id" do
    user = bcrypt_user!()
    {:ok, _} = User.update_password(user, "the new password")

    assert "$argon2id$" <> _ = stored_hash(user)
  end
end
