defmodule Flirtual.Connections.Connection.Link do
  @moduledoc "Runs `:link`: creates, refreshes or moves the connection to the account."
  use Ash.Resource.Actions.Implementation

  alias Flirtual.Connections.{Connection, Providers, Refused, Screen}

  @token_fields [:access_token, :refresh_token, :scope]

  @impl true
  def run(input, _options, %{actor: actor}) do
    %{type: type, account: account} = input.arguments

    with :ok <- ensure_enabled(type),
         {:ok, existing} <-
           Connection
           |> Ash.Query.for_read(:by_account, %{type: type, uid: account.uid}, authorize?: false)
           |> Ash.read_one(),
         {:ok, outcome} <- write(existing, type, account, actor) do
      if outcome == :linked, do: Screen.screen(actor.id, type, account)
      {:ok, outcome}
    end
  end

  defp ensure_enabled(type) do
    if Providers.enabled?(type),
      do: :ok,
      else: {:error, Refused.exception(reason: :provider_not_found)}
  end

  defp write(nil, type, account, actor) do
    attributes = Map.take(account, [:uid, :display_name, :avatar | @token_fields])

    Connection
    |> Ash.Changeset.for_create(:create, Map.put(attributes, :type, type), actor: actor)
    |> Ash.create()
    |> outcome(:linked)
  end

  defp write(%Connection{user_id: user_id} = connection, _type, account, %{id: user_id} = actor) do
    connection
    |> Ash.Changeset.for_update(:reauthorize, granted(account), actor: actor)
    |> Ash.update()
    |> outcome(:already_linked)
  end

  # Only this action may move a connection: the provider has just vouched for the account.
  defp write(%Connection{} = connection, _type, account, actor) do
    connection
    |> Ash.Changeset.for_update(:transfer, granted(account), actor: actor, authorize?: false)
    |> Ash.update()
    |> outcome(:linked)
  end

  # A provider that sent no new token keeps the old one.
  defp granted(account) do
    account
    |> Map.take(@token_fields)
    |> Map.reject(fn {_field, value} -> is_nil(value) end)
  end

  defp outcome({:ok, _connection}, outcome), do: {:ok, outcome}
  defp outcome({:error, error}, _outcome), do: {:error, error}
end
