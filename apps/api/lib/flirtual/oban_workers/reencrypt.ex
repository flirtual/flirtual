defmodule Flirtual.ObanWorkers.Reencrypt do
  use Oban.Worker,
    unique: [period: :infinity, states: [:available, :scheduled, :executing, :retryable]]

  import Ecto.Query

  require Logger

  alias Flirtual.Chat.Message
  alias Flirtual.Connection
  alias Flirtual.Encrypted
  alias Flirtual.Repo

  @fields [{Message, :text}, {Connection, :access_token}, {Connection, :refresh_token}]
  @batch_size 500

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    Enum.each(@fields, fn {schema, field} -> reencrypt(schema, field, nil) end)
  end

  defp reencrypt(schema, field, after_id) do
    prefix = schema |> purpose(field) |> Encrypted.prefix()

    rows =
      schema
      |> where([row], not is_nil(field(row, ^field)))
      |> where(
        [row],
        fragment(
          "substring(? from 1 for ?) <> ?",
          field(row, ^field),
          ^byte_size(prefix),
          ^prefix
        )
      )
      |> then(&if(after_id, do: where(&1, [row], row.id > ^after_id), else: &1))
      |> order_by(:id)
      |> limit(@batch_size)
      |> select([row], {row.id, fragment("?", field(row, ^field))})
      |> Repo.all()

    Enum.each(rows, fn {id, stored} -> reencrypt(schema, field, id, stored) end)

    if length(rows) == @batch_size, do: reencrypt(schema, field, rows |> List.last() |> elem(0))
    :ok
  end

  def reencrypt(schema, field, id, stored) do
    case Encrypted.load(stored, purpose(schema, field)) do
      {:ok, value} ->
        {count, _} =
          schema
          |> where(id: ^id)
          |> where([row], fragment("? = ?", field(row, ^field), ^stored))
          |> Repo.update_all(set: [{field, value}])

        count

      :error ->
        Logger.error("can't decrypt #{inspect(schema)} #{field} of #{id}")
        0
    end
  end

  defp purpose(schema, field) do
    {:parameterized, {Encrypted, purpose}} = schema.__schema__(:type, field)
    purpose
  end
end
