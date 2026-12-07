defmodule Flirtual.Accounts.Validations.Password do
  @moduledoc """
  The rules a password change follows, one per `rule`:

  - `:current`: the user's current password, in `current_password`, when they have one.
  - `:length`: the new `password` is 8 to 256 bytes.
  - `:confirmed`: `password_confirmation` repeats it.
  - `:changed`: it differs from the current one.
  - `:not_leaked`: Have I Been Pwned doesn't list it, unless `:prohibit_leaked_passwords` is off.
  """
  use Ash.Resource.Validation

  alias Flirtual.Errors.InvalidInput
  alias Flirtual.Accounts.PasswordHash
  alias Flirtual.LeakedPasswords

  @rules [:current, :length, :confirmed, :changed, :not_leaked]

  @impl true
  def init(options) do
    if options[:rule] in @rules,
      do: {:ok, options},
      else: {:error, "rule must be one of #{inspect(@rules)}"}
  end

  @impl true
  def describe(options), do: [message: "password rule #{options[:rule]}", vars: []]

  @impl true
  def validate(changeset, options, _context) do
    hash = changeset.data.password_hash
    password = Ash.Changeset.get_argument(changeset, :password)

    if passes?(options[:rule], hash, password, changeset),
      do: :ok,
      else: {:error, error(options[:rule], password)}
  end

  # A missing password is already refused as required.
  defp passes?(rule, _, nil, _) when rule != :current, do: true
  defp passes?(:current, nil, _, _), do: true

  defp passes?(:current, hash, _, changeset),
    do: PasswordHash.valid?(Ash.Changeset.get_argument(changeset, :current_password), hash)

  defp passes?(:length, _, password, _), do: byte_size(password) in 8..256

  defp passes?(:confirmed, _, password, changeset),
    do: Ash.Changeset.get_argument(changeset, :password_confirmation) == password

  defp passes?(:changed, nil, _, _), do: true
  defp passes?(:changed, hash, password, _), do: not PasswordHash.valid?(password, hash)

  defp passes?(:not_leaked, _, password, _) do
    not Application.get_env(:flirtual, :prohibit_leaked_passwords, true) or
      not LeakedPasswords.leaked?(password)
  end

  defp error(:current, _),
    do: InvalidInput.exception(field: :current_password, code: :invalid_password)

  defp error(:length, password) when byte_size(password) < 8,
    do: InvalidInput.exception(field: :password, code: :password_too_short)

  defp error(:length, _), do: InvalidInput.exception(field: :password, code: :password_too_long)

  defp error(:confirmed, _),
    do: InvalidInput.exception(field: :password_confirmation, code: :password_does_not_match)

  defp error(:changed, _),
    do: InvalidInput.exception(field: :password, code: :password_must_be_different)

  defp error(:not_leaked, _), do: InvalidInput.exception(field: :password, code: :leaked_password)
end
