defmodule Flirtual.Connections.Grant do
  @moduledoc """
  What an account a provider has vouched for does. For someone signed in, it's linked to them
  (`Connections.link_connection/3`). For someone who isn't, it signs in the user it's linked to,
  its tokens refreshed; or, when they're signing up, makes them an account with it. Shared by
  the OAuth redirects (`FlirtualWeb.ConnectionController`) and the native sign-in actions.
  """
  alias Flirtual.{Accounts, Connections}
  alias Flirtual.Accounts.User
  alias Flirtual.Connections.{Connection, Refused}

  @actor_load User.actor_load()

  @type outcome :: :linked | :already_linked | {:signed_in, User.t()} | {:signed_up, User.t()}

  @type error ::
          :connection_no_account
          | {:refused, Refused.reason(), Connection.t() | nil}
          | {:sign_up, term()}

  @doc """
  Resolves `account` (as the provider gave it: `uid`, `email`, tokens) of `type` for `actor`,
  or for nobody. Signing up takes `signup: true`, and `notifications` for the newsletter.
  """
  @spec resolve(User.t() | nil, map(), atom(), keyword()) :: {:ok, outcome()} | {:error, error()}
  def resolve(actor, account, type, options \\ []) do
    account =
      Map.take(account, [
        :uid,
        :display_name,
        :avatar,
        :email,
        :access_token,
        :refresh_token,
        :scope
      ])

    case {actor, linked(account.uid, type)} do
      {%User{} = user, connection} ->
        link(user, connection, account, type)

      {nil, %Connection{user: %User{} = user}} ->
        Connections.link_connection(type, account, actor: user)
        {:ok, {:signed_in, user}}

      {nil, nil} ->
        if options[:signup],
          do: sign_up(account, type, options[:notifications] == true),
          else: {:error, :connection_no_account}
    end
  end

  defp linked(uid, type) do
    Connection
    |> Ash.Query.for_read(:by_account, %{type: type, uid: uid})
    |> Ash.Query.load(user: @actor_load)
    |> Ash.read_one!(authorize?: false)
  end

  defp link(user, connection, account, type) do
    case Connections.link_connection(type, account, actor: user) do
      {:ok, status} ->
        {:ok, status}

      {:error, error} ->
        case refusal(error) do
          nil -> raise error
          reason -> {:error, {:refused, reason, connection}}
        end
    end
  end

  defp refusal(%{errors: errors}),
    do: Enum.find_value(errors, fn error -> match?(%Refused{}, error) && error.reason end)

  defp refusal(_error), do: nil

  defp sign_up(account, type, notifications) do
    case Ash.create(
           Flirtual.Accounts.User,
           %{email: account.email, notifications: notifications},
           action: :sign_up_with_connection,
           authorize?: false
         ) do
      {:ok, %{id: user_id}} ->
        user = Accounts.get_actor!(user_id)
        {:ok, :linked} = Connections.link_connection(type, account, actor: user)
        {:ok, {:signed_up, user}}

      {:error, reason} ->
        {:error, {:sign_up, reason}}
    end
  end
end
