defmodule Flirtual.Accounts.Changes.DismissNews do
  @moduledoc """
  Takes the notice the `key` argument names off the user's news too, so news is dismissed the
  way every other notice is. Authorized by the dismissal itself, which only the user may make.
  """
  use Ash.Resource.Change

  require Ash.Query

  alias Flirtual.Accounts.User

  @impl true
  def change(changeset, _options, _context), do: dismiss(changeset)

  @impl true
  def atomic(changeset, _options, _context), do: {:ok, dismiss(changeset)}

  defp dismiss(changeset) do
    key = Ash.Changeset.get_argument(changeset, :key)

    Ash.Changeset.after_action(changeset, fn _changeset, preferences ->
      User
      |> Ash.Query.filter(id == ^preferences.user_id)
      |> Ash.bulk_update(:dismiss_news, %{news: [key]},
        authorize?: false,
        strategy: :atomic,
        return_errors?: true
      )
      |> case do
        %Ash.BulkResult{status: :success} -> {:ok, preferences}
        %Ash.BulkResult{errors: errors} -> {:error, errors}
      end
    end)
  end
end
