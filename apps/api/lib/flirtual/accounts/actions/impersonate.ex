defmodule Flirtual.Accounts.Actions.Impersonate do
  @moduledoc """
  Signs an admin in as someone else, to see the app as they do: a session for that user whose
  `sudoer_id` is the admin, kept when they move on to someone else. Answers with the user as
  `StrategyAction.signed_in/2` gives them.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Accounts.{Actions.StrategyAction, Sessions, User}
  alias Flirtual.Errors.Failed

  @impl true
  def run(input, _options, context) do
    user_id = Ash.ActionInput.get_argument(input, :user_id)
    session = input.context.session
    sudoer_id = session.sudoer_id || context.actor.id

    with {:ok, user} <- Ash.get(User, user_id, authorize?: false),
         :ok <- someone_else(user, sudoer_id),
         :ok <- not_deleted(user),
         {:ok, token, _claims} <- Sessions.start(user.id, sudoer_id: sudoer_id) do
      StrategyAction.signed_in(user, token)
    end
  end

  defp someone_else(%User{id: id}, id),
    do: {:error, Failed.exception(status: 400, code: :impersonating_self)}

  defp someone_else(_user, _sudoer_id), do: :ok

  defp not_deleted(%User{deleted_at: nil}), do: :ok

  defp not_deleted(_user),
    do: {:error, Failed.exception(status: 409, code: :account_deleted)}
end
