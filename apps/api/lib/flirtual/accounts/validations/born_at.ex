defmodule Flirtual.Accounts.Validations.BornAt do
  @moduledoc """
  A new `born_at`: a real birthday, which moderation hasn't locked, from someone who is either
  clearly 18 or over in every timezone or clearly under it. Someone under 18 is let through, to
  be banned (`Flirtual.Accounts.Changes.BanOrFlagUnderage`), unless they already passed an age check,
  which makes the birthday the doubtful part.
  """
  use Ash.Resource.Validation

  alias Flirtual.Errors.InvalidInput
  alias Flirtual.Moderation.AgeVerification

  @impl true
  def describe(_options), do: [message: "born_at is a plausible birthday", vars: []]

  @impl true
  def validate(changeset, _options, _context) do
    user = changeset.data

    with true <- Ash.Changeset.changing_attribute?(changeset, :born_at),
         %Date{} = born_at <- Ash.Changeset.get_attribute(changeset, :born_at) do
      cond do
        not is_nil(user.born_at) and :dob_locked in user.tags ->
          error(:already_set)

        Date.before?(born_at, ~D[1901-01-03]) ->
          error(:invalid_age)

        Date.after?(born_at, Date.add(Date.utc_today(), -367)) ->
          error(:invalid_age)

        Flirtual.User.underage?(born_at) == :maybe ->
          error(:ambiguous_age)

        Flirtual.User.underage?(born_at) and AgeVerification.passed?(user.id) ->
          error(:ambiguous_age)

        true ->
          :ok
      end
    else
      _ -> :ok
    end
  end

  defp error(code), do: {:error, InvalidInput.exception(field: :born_at, code: code)}
end
