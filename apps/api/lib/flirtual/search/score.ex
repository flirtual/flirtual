defmodule Flirtual.Search.Score do
  @moduledoc """
  How well a document suits the viewer: the sum of the weighted factors
  `Flirtual.Matchmaking.Query` plans, as one expression Manticore computes per document.
  """
  use Ash.Resource.Calculation

  import Ash.Expr

  alias Flirtual.Search.Document

  @ln2 0.6931471805599453

  @impl true
  def expression(_opts, %{arguments: arguments}) do
    arguments.factors
    |> Enum.map(&factor(&1, arguments))
    |> Enum.reject(&is_nil/1)
    |> case do
      [] -> expr(0.0)
      [first | rest] -> Enum.reduce(rest, first, &expr(^&2 + ^&1))
    end
  end

  defp factor({:token, token, weight}, _arguments),
    do: expr(^float(weight) * if(has(boosts, ^Document.hash(token)), do: 1.0, else: 0.0))

  # Same-country people without a geolocation or timezone of their own can't earn those
  # proximity boosts, so they get these instead.
  defp factor({:token_missing, token, :geolocation, weight}, _arguments),
    do:
      expr(
        ^float(weight) *
          if(not has_geo and has(boosts, ^Document.hash(token)), do: 1.0, else: 0.0)
      )

  defp factor({:token_missing, token, :tz_norm, weight}, _arguments),
    do:
      expr(
        ^float(weight) *
          if(tz_norm >= 900 and has(boosts, ^Document.hash(token)), do: 1.0, else: 0.0)
      )

  # Scaled by the liker's pickiness, so a selective person's like weighs more.
  defp factor({:liked_me, _weight}, %{liked_me_ids: []}), do: nil

  defp factor({:liked_me, weight}, %{liked_me_ids: ids}),
    do:
      expr(
        ^float(weight) * if(id in ^Enum.map(ids, &Document.hash/1), do: 1.0, else: 0.0) *
          like_multiplier
      )

  defp factor({:in_field, field, values, weight}, _arguments),
    do: expr(^float(weight) * if(^matches(field, values), do: 1.0, else: 0.0))

  defp factor({:none_in_fields, fields, weight}, _arguments) do
    any =
      fields
      |> Enum.map(fn {field, values} -> matches(field, values) end)
      |> Enum.reduce(&expr(^&2 or ^&1))

    expr(^float(weight) * if(^any, do: 0.0, else: 1.0))
  end

  defp factor({:personality, origins, weight}, _arguments) do
    origins
    |> Enum.map(fn {trait, origin} ->
      closeness = expr(1.0 - type(abs(^ref(trait) - ^origin), :float) / 6.0)
      expr(^float(weight) * if(^closeness > 0.0, do: ^closeness, else: 0.0))
    end)
    |> Enum.reduce(&expr(^&2 + ^&1))
  end

  # Timezones are on a circle of 48 half hours; closeness falls to nothing 6 hours away.
  defp factor({:tz, target, weight}, _arguments) do
    difference = expr(abs(tz_norm - ^target))
    distance = expr(if(^difference < 48 - ^difference, do: ^difference, else: 48 - ^difference))
    closeness = expr(1.0 - type(^distance, :float) / 12.0)

    expr(
      ^float(weight) *
        if(tz_norm < 900, do: if(^closeness > 0.0, do: ^closeness, else: 0.0), else: 0.0)
    )
  end

  # Halves for every two weeks someone has been away, after the first day.
  defp factor({:active, weight}, %{now: now}) do
    days_away = expr(type(^now - active_at, :float) / 86_400.0 - 1.0)
    decay(weight, days_away, 14.0)
  end

  # Halves every 4,000 km beyond the first 100.
  defp factor({:geo, {latitude, longitude}, weight}, _arguments) do
    beyond = expr(geodist(lat, lon, ^(latitude * 1.0), ^(longitude * 1.0)) - 100.0)
    expr(if(has_geo, do: ^decay(weight, beyond, 4000.0), else: 0.0))
  end

  # Halves every three years outside the viewer's preferred age range.
  defp factor({:age_closeness, origin, offset_days, weight}, _arguments) do
    days_outside =
      expr(type(abs(dob - ^Document.unix(origin)), :float) / 86_400.0 - ^(offset_days * 1.0))

    decay(weight, days_outside, 1095.0)
  end

  # Halves every three years the viewer is outside the person's own preferred age range.
  defp factor({:reverse_age, age, weight}, _arguments) do
    years_outside =
      expr(
        type(if(agemin - ^age > ^age - agemax, do: agemin - ^age, else: ^age - agemax), :float)
      )

    decay(weight, years_outside, 3.0)
  end

  defp factor({:random, weight}, _arguments), do: expr(^float(weight) * rand())

  defp decay(weight, distance, half_life),
    do:
      expr(
        ^float(weight) *
          exp(-(^@ln2) * if(^distance > 0.0, do: ^distance, else: 0.0) / ^half_life)
      )

  @doc "Whether a field holds any of the values: any of its values, for a multi-value field."
  def matches("country", values), do: expr(country in ^Enum.map(values, &Document.hash/1))

  def matches(field, values),
    do: expr(intersects(^ref(field_name(field)), ^Enum.map(values, &Document.hash/1)))

  def field_name(field)
      when field in ~w(tags tags_lf languages boosts country dob hidden_from_nonvisible),
      do: String.to_existing_atom(field)

  defp float(number), do: number * 1.0
end
