defmodule Flirtual.ObanWorkers.RefreshConnection do
  use Oban.Worker,
    queue: :connections,
    max_attempts: 5,
    unique: [
      period: :infinity,
      fields: [:worker, :queue],
      states: [:available, :scheduled, :retryable]
    ]

  use Flirtual.Logger, :connection

  require Ash.Query

  alias Flirtual.Connections.Connection
  alias Flirtual.Discord

  @batch_size 100
  @request_interval 100

  def enqueue(after_id \\ nil, options \\ []) do
    %{"after" => after_id}
    |> new(options)
    |> Oban.insert()
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"after" => after_id}}) do
    connections = batch(after_id)

    case refresh_all(connections, after_id) do
      {:done, _} when length(connections) < @batch_size ->
        :ok

      {:done, last_id} ->
        continue(last_id)

      {:rate_limited, last_id, retry_after} ->
        continue(last_id, schedule_in: retry_after)

      # Retrying can't fix a missing or rejected bot token.
      {:fatal, reason} ->
        log(:critical, [:refresh], reason)
        {:cancel, reason}
    end
  end

  defp batch(after_id) do
    Connection
    |> Ash.Query.filter(type == :discord)
    |> then(&if(after_id, do: Ash.Query.filter(&1, id > ^after_id), else: &1))
    |> Ash.Query.sort(id: :asc)
    |> Ash.Query.limit(@batch_size)
    |> Ash.read!(authorize?: false)
  end

  defp refresh_all(connections, after_id) do
    Enum.reduce_while(connections, {:done, after_id}, fn connection, {:done, previous_id} ->
      case refresh(connection) do
        {:rate_limited, retry_after} ->
          {:halt, {:rate_limited, previous_id, retry_after}}

        {:fatal, reason} ->
          {:halt, {:fatal, reason}}

        :ok ->
          Process.sleep(@request_interval)
          {:cont, {:done, connection.id}}
      end
    end)
  end

  defp continue(after_id, options \\ []) do
    with {:ok, _job} <- enqueue(after_id, options), do: :ok
  end

  defp refresh(%Connection{} = connection) do
    case Discord.get_user(connection.uid) do
      {:ok, profile} ->
        store_profile(connection, profile)

      {:error, {:rate_limited, retry_after}} ->
        {:rate_limited, retry_after}

      {:error, reason} when reason in [:missing_bot_token, :unauthorized] ->
        {:fatal, reason}

      # Account no longer exists, or a Discord error. Leave the stored username
      # as-is.
      {:error, _reason} ->
        :ok
    end
  end

  # Written, and `updated_at` bumped, only if something changed.
  defp store_profile(%Connection{} = connection, profile) do
    connection
    |> Ash.Changeset.for_update(
      :refresh_profile,
      %{display_name: profile.display_name, avatar: profile.avatar},
      authorize?: false
    )
    |> Ash.update()
    |> case do
      {:ok, _} ->
        :ok

      {:error, error} ->
        log(:error, [:refresh], connection_id: connection.id, error: error)
        :ok
    end
  end
end
