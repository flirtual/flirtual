defmodule Flirtual.Accounts.Validations.Email do
  @moduledoc """
  The rules a new `email` follows, one per `rule`:

  - `:format`: an address with a valid domain, at most 254 characters.
  - `:confirmed`: `email_confirmation` repeats it, when given; adding an email to an account
    that signed up without one doesn't ask for it.
  - `:changed`: it differs from the current one.
  - `:allowed`: its domain is neither disposable nor flagged.
  - `:available`: no other account has it.
  """
  use Ash.Resource.Validation

  require Ash.Query

  alias Flirtual.Accounts.User
  alias Flirtual.Moderation.Screening
  alias Flirtual.Errors.InvalidInput

  @rules [:format, :confirmed, :changed, :allowed, :available]

  @impl true
  def init(options) do
    if options[:rule] in @rules,
      do: {:ok, options},
      else: {:error, "rule must be one of #{inspect(@rules)}"}
  end

  @impl true
  def describe(options), do: [message: "email rule #{options[:rule]}", vars: []]

  @impl true
  def validate(changeset, options, _context) do
    case Ash.Changeset.get_argument(changeset, :email) do
      nil ->
        :ok

      email ->
        if passes?(options[:rule], email, changeset),
          do: :ok,
          else: {:error, error(options[:rule])}
    end
  end

  defp passes?(:format, email, _), do: Flirtual.Accounts.EmailAddress.valid?(email)

  defp passes?(:confirmed, email, changeset) do
    Ash.Changeset.get_argument(changeset, :email_confirmation) in [nil, email]
  end

  defp passes?(:changed, email, changeset), do: email != changeset.data.email

  defp passes?(:allowed, email, _), do: Screening.allowed_email?(email)

  defp passes?(:available, email, changeset) do
    not (User
         |> Ash.Query.filter(email == ^email)
         |> then(&if(id = changeset.data.id, do: Ash.Query.filter(&1, id != ^id), else: &1))
         |> Ash.exists?(authorize?: false))
  end

  defp error(:format),
    do: InvalidInput.exception(field: :email, code: :must_be_a_valid_email_address)

  defp error(:confirmed),
    do: InvalidInput.exception(field: :email_confirmation, code: :does_not_match_confirmation)

  defp error(:changed), do: InvalidInput.exception(field: :email, code: :email_must_be_different)
  defp error(:allowed), do: InvalidInput.exception(field: :email, code: :email_domain_blocked)
  defp error(:available), do: InvalidInput.exception(field: :email, code: :email_in_use)
end
