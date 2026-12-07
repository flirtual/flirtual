defmodule Flirtual.Accounts.Actions.Unsubscribe do
  @moduledoc "Turns off every email for whoever the unsubscribe link's token belongs to."
  use Ash.Resource.Actions.Implementation

  require Ash.Query

  alias Flirtual.Accounts.EmailNotifications

  @off %{matches: false, messages: false, likes: false, reminders: false, newsletter: false}

  @impl true
  def run(input, _options, _context) do
    EmailNotifications
    |> Ash.Query.filter(preferences.user.unsubscribe_token == ^input.arguments.token)
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, %EmailNotifications{} = notifications} ->
        with {:ok, _} <- Ash.update(notifications, @off, action: :update, authorize?: false),
             do: :ok

      {:ok, nil} ->
        {:error, Ash.Error.Query.NotFound.exception([])}

      error ->
        error
    end
  end
end
