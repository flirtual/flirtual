defmodule Flirtual.Moderation.UserSearch do
  @moduledoc """
  The moderators' user search: a wildcard match (`*` any run, `?` any character) over every
  identifier, biography, prompt and moderator text, ranked by trigram similarity on request; a
  bare `YYYY-MM-DD` matches a date of birth, and a bare two-letter code a country.
  """
  import Ash.Expr
  import Flirtual.Utilities, only: [to_ilike_pattern: 1]

  require Ash.Query
  require Ash.Sort

  alias Flirtual.Accounts.User
  alias Flirtual.Data.Plan

  # Order determines priority of similarity.
  @identifier_fields [
    :id,
    {:profile, :display_name},
    {:profile, :slug},
    :username,
    {:connections, :uid},
    {:connections, :display_name},
    {:profile, :vrchat},
    {:profile, :vrchat_name},
    {:profile, :discord},
    {:profile, :facetime},
    :email,
    :previous_email,
    :phone_number,
    :previous_phone_number,
    :stripe_id,
    :chargebee_id,
    :revenuecat_id,
    :listmonk_id
  ]

  @default_search_fields @identifier_fields ++
                           [
                             {:profile, :biography},
                             {:prompts, :response},
                             :moderator_message,
                             :moderator_note
                           ]

  # The search's sorts by the attribute behind each: moderators see the exact times.
  @sort_attributes %{active_at: :exact_active_at, banned_at: :exact_banned_at}

  @doc "Ids of users with an identifier (id, names, emails, connections) matching the search."
  @spec identified_by(String.t()) :: [String.t()]
  def identified_by(value) do
    User
    |> Ash.Query.filter(^fields_condition(@identifier_fields, value, to_ilike_pattern(value)))
    |> ids()
  end

  @doc """
  A page of the ids of users matching the moderator's search, `limit` at a time from `offset`,
  and whether there are more.
  """
  def search(arguments) do
    value = String.trim(arguments.search)
    sort_order = if arguments.order == :asc, do: :asc_nils_first, else: :desc_nils_last

    ids =
      User
      |> apply_search(value)
      |> then(
        &if status = arguments[:status],
          do: Ash.Query.filter(&1, status == ^status),
          else: &1
      )
      |> then(&Enum.reduce(arguments.tags, &1, fn tag, query -> filter_tag(query, tag) end))
      |> sort(arguments.sort, sort_order, value)
      |> Ash.Query.limit(arguments.limit + 1)
      |> Ash.Query.offset(arguments.offset)
      |> ids()

    {:ok, %{ids: Enum.take(ids, arguments.limit), has_more: length(ids) > arguments.limit}}
  end

  defp ids(query) do
    query
    |> Ash.Query.select([:id])
    |> Ash.read!(authorize?: false)
    |> Enum.map(& &1.id)
  end

  defp filter_tag(query, "premium_subscription"),
    do: Ash.Query.filter(query, ^premium_condition(:subscription))

  defp filter_tag(query, "lifetime_premium"),
    do: Ash.Query.filter(query, ^premium_condition(:lifetime))

  defp filter_tag(query, "promotional_premium"),
    do: Ash.Query.filter(query, ^premium_condition(:promotional))

  defp filter_tag(query, tag),
    do: Ash.Query.filter(query, fragment("?::citext = any(?::citext[])", ^tag, tags))

  # Match the raw characters literally, escaping SQL wildcards so `*`, `?` and
  # `,` match themselves.
  defp to_literal_pattern(value) do
    escaped =
      value
      |> String.replace("\\", "\\\\")
      |> String.replace("%", "\\%")
      |> String.replace("_", "\\_")

    "%" <> escaped <> "%"
  end

  defp field_condition({:profile, key}, _term, pattern),
    do: expr(ilike(^ref([:profile], key), ^pattern))

  defp field_condition({:connections, key}, _term, pattern),
    do: expr(exists(connections, ilike(^ref(key), ^pattern)))

  defp field_condition({:prompts, key}, _term, pattern),
    do: expr(exists(profile.prompts, ilike(^ref(key), ^pattern)))

  defp field_condition(key, term, pattern) when is_atom(key) do
    case Ash.Resource.Info.attribute(User, key).type do
      Ash.Type.String ->
        expr(ilike(^ref(key), ^pattern))

      Ash.Type.Integer ->
        case Integer.parse(term) do
          {value, ""} when value in -2_147_483_648..2_147_483_647 -> expr(^ref(key) == ^value)
          _ -> nil
        end

      type ->
        case Ash.Type.cast_input(type, term, []) do
          {:ok, value} when not is_nil(value) -> expr(^ref(key) == ^value)
          _ -> nil
        end
    end
  end

  defp combine(nil, condition, _operator), do: condition
  defp combine(condition, nil, _operator), do: condition
  defp combine(left, right, :and), do: expr(^left and ^right)
  defp combine(left, right, :or), do: expr(^left or ^right)

  defp fields_condition(fields, term, pattern) do
    Enum.reduce(fields, nil, fn field, condition ->
      combine(condition, field_condition(field, term, pattern), :or)
    end)
  end

  # Match every field against the whole value with our wildcard syntax (`*` → any
  # run, `?` → any char, comma literal), plus a literal `*` verbatim. A comma also
  # searches biographies for the comma-separated terms ANDed together.
  defp search_condition(fields, value) do
    all_fields = fields_condition(fields, value, to_ilike_pattern(value))

    literal =
      if String.contains?(value, "*") do
        fields_condition(fields, value, to_literal_pattern(value))
      end

    biography =
      if String.contains?(value, ",") do
        value
        |> String.split(",", trim: true)
        |> Enum.reduce(nil, fn term, condition ->
          combine(condition, expr(ilike(profile.biography, ^to_ilike_pattern(term))), :and)
        end)
      end

    all_fields
    |> combine(literal, :or)
    |> combine(biography, :or)
  end

  defp similarity({:profile, key}, value),
    do: expr(fragment("similarity(?, ?)", ^ref([:profile], key), ^value))

  # The best match among a user's connections or prompts.
  defp similarity({:connections, :uid}, value),
    do:
      expr(
        fragment(
          "(select max(similarity(uid, ?)) from connections where user_id = ?)",
          ^value,
          id
        )
      )

  defp similarity({:connections, :display_name}, value),
    do:
      expr(
        fragment(
          "(select max(similarity(display_name, ?)) from connections where user_id = ?)",
          ^value,
          id
        )
      )

  defp similarity({:prompts, :response}, value),
    do:
      expr(
        fragment(
          "(select max(similarity(response, ?)) from profile_prompts where profile_id = ?)",
          ^value,
          id
        )
      )

  defp similarity(key, value) do
    if Ash.Resource.Info.attribute(User, key).type == Ash.Type.String,
      do: expr(fragment("similarity(?, ?)", ^ref(key), ^value))
  end

  defp sort(query, :similarity, order, value) when value != "" do
    sorts =
      for field <- @default_search_fields,
          similarity = similarity(field, value),
          do: {Ash.Sort.expr_sort(^similarity, :float), order}

    Ash.Query.sort(query, sorts ++ [id: :desc])
  end

  defp sort(query, :similarity, _order, _value), do: Ash.Query.sort(query, id: :desc)

  defp sort(query, field, order, _value),
    do: Ash.Query.sort(query, [{Map.get(@sort_attributes, field, field), order}, id: :desc])

  # A two-letter search filters by country instead of searching: the profile's country, or a
  # region in `regions` from that country.
  defp parse_country(value) do
    if value =~ ~r/^[A-Za-z]{2}$/, do: String.downcase(value)
  end

  defp country_condition(code) do
    region = String.upcase(code)

    expr(
      profile.country == ^code or
        fragment(
          "EXISTS (SELECT 1 FROM unnest(?) AS region WHERE region = ? OR region ILIKE ?)",
          regions,
          ^region,
          ^"%, #{region}"
        )
    )
  end

  # A `YYYY-MM-DD` search filters by date of birth instead of searching.
  defp parse_born_at(value) do
    with true <- value =~ ~r/^\d{4}-\d{2}-\d{2}$/,
         {:ok, date} <- Date.from_iso8601(value) do
      date
    else
      _ -> nil
    end
  end

  defp premium_condition(:subscription),
    do: premium_condition(expr(kind == :subscription and store != :promotional))

  defp premium_condition(:lifetime),
    do: premium_condition(expr(kind == :one_time and store != :promotional))

  defp premium_condition(:promotional), do: premium_condition(expr(store == :promotional))

  @premium_plans for %Plan{product: "premium", id: id} <- Plan.all(), do: id

  defp premium_condition(condition) do
    expr(
      exists(
        entitlements,
        plan_id in ^@premium_plans and (is_nil(entitled_until) or entitled_until > now()) and
          ^condition
      )
    )
  end

  defp apply_search(query, ""), do: query

  defp apply_search(query, value) do
    cond do
      date = parse_born_at(value) ->
        Ash.Query.filter(query, born_at == ^date)

      code = parse_country(value) ->
        Ash.Query.filter(query, ^country_condition(code))

      condition = search_condition(@default_search_fields, value) ->
        Ash.Query.filter(query, ^condition)

      true ->
        query
    end
  end
end
