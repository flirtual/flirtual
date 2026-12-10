defmodule Flirtual.ObanWorkers.RevokeConnection do
  use Oban.Worker, queue: :default, max_attempts: 10

  alias Flirtual.Connection
  alias Flirtual.Encrypted

  @purpose "revoke_connection"

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}), do: args |> connection() |> Connection.revoke()

  def new_for(%Connection{} = connection) do
    tokens =
      %{"access_token" => connection.access_token, "refresh_token" => connection.refresh_token}
      |> Jason.encode!()
      |> Encrypted.encrypt(@purpose)
      |> Base.encode64()

    new(%{"type" => to_string(connection.type), "tokens" => tokens})
  end

  def connection(%{"type" => type, "tokens" => tokens}) do
    {:ok, json} = tokens |> Base.decode64!() |> Encrypted.decrypt(@purpose)
    %{"access_token" => access_token, "refresh_token" => refresh_token} = Jason.decode!(json)

    %Connection{
      type: String.to_existing_atom(type),
      access_token: access_token,
      refresh_token: refresh_token
    }
  end

  def connection(%{"type" => type} = args) do
    %Connection{
      type: String.to_existing_atom(type),
      access_token: args["access_token"],
      refresh_token: args["refresh_token"]
    }
  end
end
