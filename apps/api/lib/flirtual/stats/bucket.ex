defmodule Flirtual.Stats.Bucket do
  @moduledoc """
  The stats bucket, which the analytics job fills: `index.json`, listing each stat, and a CSV
  for each one.
  """
  alias Flirtual.Errors.{Failed, InvalidInput}

  # Allowed filename characters.
  @name_pattern ~r/^[a-z0-9_]+$/

  def index do
    with {:ok, body} <- get_object("index.json") do
      Jason.decode(body)
    end
  end

  def series(name) do
    with {:ok, body} <- csv(name) do
      {:ok, Map.put(parse_csv(body), :name, name)}
    end
  end

  defp csv(name) do
    if is_binary(name) and Regex.match?(@name_pattern, name),
      do: get_object(name <> ".csv"),
      else: {:error, InvalidInput.exception(field: :name, code: :invalid_stat_name)}
  end

  defp get_object(key) do
    if Application.get_env(:flirtual, :local_uploads?) do
      {:error, Failed.exception(status: 503, code: :stats_unavailable)}
    else
      bucket = Application.fetch_env!(:flirtual, :buckets).stats

      case ExAws.S3.get_object(bucket, key) |> ExAws.request() do
        {:ok, %{body: body}} ->
          {:ok, body}

        {:error, {:http_error, 404, _}} ->
          {:error, Failed.exception(status: 404, code: :stat_not_found)}

        {:error, _} ->
          {:error, Failed.exception(status: 502, code: :stats_unavailable)}
      end
    end
  end

  # A stat's value columns are named by its header: a plain series carries one,
  # a funnel carries a column per step, a distribution carries a column per
  # quartile. `date` and `cohort_date` stay strings so the frontend can pick
  # which one to plot against.
  @date_columns ["date", "cohort_date"]

  # Rows are positional rather than keyed by column name, as the CSV is.
  defp parse_csv(body) do
    case String.split(body, ["\r\n", "\n"], trim: true) do
      [] ->
        %{columns: [], rows: []}

      [header | rows] ->
        columns = String.split(header, ",")
        %{columns: columns, rows: Enum.map(rows, &parse_row(&1, columns))}
    end
  end

  defp parse_row(line, columns) do
    line
    |> String.split(",")
    |> then(&Enum.zip(columns, &1))
    |> Enum.map(fn
      {column, value} when column in @date_columns -> value
      {_, value} -> parse_value(value)
    end)
  end

  defp parse_value(value) do
    case Float.parse(value) do
      {number, _} -> number
      :error -> nil
    end
  end
end
