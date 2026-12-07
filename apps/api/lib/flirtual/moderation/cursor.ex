defmodule Flirtual.Moderation.Cursor do
  @moduledoc """
  A position in the Mod Queue, which pages through events and reports together, ordered by
  `(created_at, kind, id)`: `"<created_at>,<kind>,<id>"`. Ids only order rows within a table, so
  ties across tables break on kind.
  """
  require Ash.Query

  alias Flirtual.LegacyShortUUID

  @kinds ["event", "report"]

  @type t :: {DateTime.t(), String.t(), String.t()}

  @spec parse(String.t() | nil) :: {:ok, t() | nil} | :error
  def parse(nil), do: {:ok, nil}

  def parse(value) when is_binary(value) do
    with [at, kind, id] when kind in @kinds <- String.split(value, ","),
         {:ok, at, _} <- DateTime.from_iso8601(at),
         {:ok, _} <- Ash.Type.cast_input(LegacyShortUUID, id) do
      {:ok, {DateTime.truncate(at, :second), kind, id}}
    else
      _ -> :error
    end
  end

  @doc "Rows of `own_kind` that come after the cursor in the given order."
  @spec after_cursor(Ash.Query.t(), t() | nil, String.t(), :asc | :desc) :: Ash.Query.t()
  def after_cursor(query, nil, _, _), do: query

  def after_cursor(query, {at, kind, id}, kind, :desc),
    do: Ash.Query.filter(query, created_at < ^at or (created_at == ^at and id < ^id))

  def after_cursor(query, {at, kind, id}, kind, :asc),
    do: Ash.Query.filter(query, created_at > ^at or (created_at == ^at and id > ^id))

  def after_cursor(query, {at, kind, _}, own_kind, :desc) when own_kind < kind,
    do: Ash.Query.filter(query, created_at <= ^at)

  def after_cursor(query, {at, _, _}, _, :desc), do: Ash.Query.filter(query, created_at < ^at)

  def after_cursor(query, {at, kind, _}, own_kind, :asc) when own_kind > kind,
    do: Ash.Query.filter(query, created_at >= ^at)

  def after_cursor(query, {at, _, _}, _, :asc), do: Ash.Query.filter(query, created_at > ^at)
end
