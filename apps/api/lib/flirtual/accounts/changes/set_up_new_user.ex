defmodule Flirtual.Accounts.Changes.SetUpNewUser do
  @moduledoc """
  Sets up an account the phone strategy's sign-in just made (its preferences, profile and
  identifiers, as `Flirtual.Users` does for every new account), with the number confirmed by
  the code it signed in with. An account that's already set up has a slug.
  """
  use Ash.Resource.Change

  @impl true
  def change(changeset, _options, _context) do
    Ash.Changeset.after_action(changeset, fn
      _changeset, %{slug: nil} = user ->
        with {:ok, _} <- Flirtual.Users.set_up_phone_user(user.id), do: {:ok, user}

      _changeset, user ->
        {:ok, user}
    end)
  end
end
