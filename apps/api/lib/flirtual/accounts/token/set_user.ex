defmodule Flirtual.Accounts.Token.SetUser do
  @moduledoc "Keeps the id of the user a token names as its subject beside it, to join on."
  use Ash.Resource.Change

  alias Flirtual.Accounts.Token

  @impl true
  def change(changeset, _options, _context) do
    with subject when is_binary(subject) <- Ash.Changeset.get_attribute(changeset, :subject),
         {:ok, user_id} <- Token.user_id(subject) do
      Ash.Changeset.force_change_attribute(changeset, :user_id, user_id)
    else
      _ -> changeset
    end
  end
end
