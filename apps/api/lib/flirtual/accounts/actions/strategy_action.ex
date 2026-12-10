defmodule Flirtual.Accounts.Actions.StrategyAction do
  @moduledoc """
  Runs a phase of an AshAuthentication strategy from a generic action, so a route can reach the
  strategy's own actions (a read, or an update on the user its token names) as one call.

  Options: `strategy`, the strategy or add-on's name; `phase`, as `AshAuthentication.Strategy`
  names it; `params`, the strategy's parameter for each of the action's arguments.

  A token the strategy refuses (spent, expired or forged) is invalid input on the action's
  `token` argument, so a form can say the link no longer works.

  When the phase signs the user in, it answers with them as they see themselves, carrying the
  new session's `token` in metadata for the route to store (`FlirtualWeb.Authentication`);
  otherwise with nothing.
  """
  use Ash.Resource.Actions.Implementation

  alias AshAuthentication.Errors.{AuthenticationFailed, InvalidToken}
  alias AshAuthentication.{Info, Strategy}
  alias Flirtual.Errors.InvalidInput

  @impl true
  def run(input, options, context) do
    strategy = Info.strategy!(input.resource, options[:strategy])

    params =
      Map.new(options[:params], fn {argument, param} ->
        {to_string(param), Ash.ActionInput.get_argument(input, argument)}
      end)

    case Strategy.action(strategy, options[:phase], params, Ash.Context.to_opts(context)) do
      {:ok, %{__metadata__: %{token: token}} = user} ->
        signed_in(user, token)

      {:ok, _user} ->
        :ok

      :ok ->
        :ok

      {:error, %error{}} when error in [AuthenticationFailed, InvalidToken] ->
        {:error, InvalidInput.exception(field: :token, code: :invalid_token)}

      {:error, error} ->
        {:error, error}
    end
  end

  @doc """
  The user a strategy signed in, read again as themselves, with the new session's `token` in
  metadata. The strategy read them as nobody, through no policy of theirs; this reads them as
  the actor every request has (`Flirtual.Accounts.get_actor/1`), so they get what they may see.
  A deleted account's session is ended at once, and refused as `invalid_credentials`.
  """
  def signed_in(%resource{} = user, token) do
    with :ok <- not_deleted(resource, user.id, token),
         {:ok, user} <- Ash.get(resource, user.id, actor: Flirtual.Accounts.get_actor!(user.id)),
         do: {:ok, Ash.Resource.put_metadata(user, :token, token)}
  end

  # A deleted account is kept only while it's retained, and never signs in again.
  defp not_deleted(resource, user_id, token) do
    case Ash.get(resource, user_id, authorize?: false) do
      {:ok, %{deleted_at: nil}} ->
        :ok

      _ ->
        Flirtual.Accounts.Sessions.finish(token)
        {:error, Flirtual.Errors.Failed.exception(status: 401, code: :invalid_credentials)}
    end
  end
end
