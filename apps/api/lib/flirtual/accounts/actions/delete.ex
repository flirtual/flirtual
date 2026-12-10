defmodule Flirtual.Accounts.Actions.Delete do
  @moduledoc """
  Deletes the account `user_id` names: erases it (`destroy`), unless it's retained and its own
  user is deleting it, when it's only hidden until its retention ends (`defer_deletion`). Each
  of those decides who may run it.
  """
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Accounts.User

  @impl true
  def run(input, _options, context) do
    options = Ash.Context.to_opts(context)
    arguments = Map.take(input.arguments, [:reason, :comment, :current_password])

    with {:ok, user} <- read(input.arguments.user_id) do
      delete(user, User.retained?(user) and user.id == context.actor.id, arguments, options)
    end
  end

  defp delete(user, true = _deferred?, arguments, options) do
    with {:ok, _} <-
           user
           |> Ash.Changeset.for_update(:defer_deletion, arguments, options)
           |> Ash.update(),
         do: :ok
  end

  defp delete(user, false, arguments, options) do
    user
    |> Ash.Changeset.for_destroy(:destroy, arguments, options)
    |> Ash.destroy()
  end

  # Unauthorized, to see whether it's retained, which only admins may read.
  defp read(user_id) do
    User
    |> Ash.Query.for_read(:by_reference, %{user_id: user_id}, authorize?: false)
    |> Ash.read_one(not_found_error?: true)
  end
end
