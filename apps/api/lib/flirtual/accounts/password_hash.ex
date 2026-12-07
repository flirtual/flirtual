defmodule Flirtual.Accounts.PasswordHash do
  @moduledoc """
  How passwords are stored: new ones as Argon2id, with argon2_elixir's RFC 9106 defaults.

  Hashes from before the switch are bcrypt and still verify; `outdated?/1` picks them out so a
  login can store the password again as Argon2id (`Flirtual.Accounts.rehash_password/2`).
  """
  @behaviour AshAuthentication.HashProvider

  @impl true
  def hash(password) when is_binary(password), do: {:ok, Argon2.hash_pwd_salt(password)}

  @doc "Whether `password` is the one `hash` was made from. A missing hash still takes as long."
  @impl true
  def valid?(password, hash) when is_binary(password) and byte_size(password) > 0 do
    case hash do
      "$argon2" <> _ -> Argon2.verify_pass(password, hash)
      "$2" <> _ -> Bcrypt.verify_pass(password, hash)
      _ -> simulate()
    end
  end

  def valid?(_password, _hash), do: simulate()

  @impl true
  def simulate, do: Argon2.no_user_verify()

  @doc "Whether `hash` predates Argon2id and should be replaced once its password is known."
  def outdated?("$argon2id$" <> _), do: false
  def outdated?(hash), do: is_binary(hash)

  @impl true
  def minimum_entropy, do: 0

  @impl true
  def deterministic?, do: false
end
