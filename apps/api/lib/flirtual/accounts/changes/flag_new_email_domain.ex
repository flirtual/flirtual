defmodule Flirtual.Accounts.Changes.FlagNewEmailDomain do
  @moduledoc "Flags the user for moderators when nobody else confirmed has an email at their domain."
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, record ->
      with :ok <- Flirtual.Moderation.Screening.check_new_email_domain(record.id, record.email),
           do: {:ok, record}
    end)
  end
end
