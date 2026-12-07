defmodule Flirtual.Accounts.Changes.FlagHoneypot do
  @moduledoc "Flags the new account for moderators when the hidden `url` field came back filled in."
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    url = Ash.Changeset.get_argument(changeset, :url)

    Ash.Changeset.after_action(changeset, fn _changeset, user ->
      with :ok <- Flirtual.Moderation.Screening.check_honeypot(user.id, url), do: {:ok, user}
    end)
  end
end
