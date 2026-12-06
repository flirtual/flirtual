defmodule Flirtual.Moderation.UserSearch do
  @moduledoc """
  The moderators' user search: a wildcard match (`*` any run, `?` any character) over every
  identifier, biography, prompt and moderator text, ranked by trigram similarity on request; a
  bare `YYYY-MM-DD` matches a date of birth, and a bare two-letter code a country.
  """
  import Ecto.Query
  import Flirtual.Utilities, only: [to_ilike_pattern: 1]

  alias Flirtual.{Connection, Entitlement, LegacyShortUUID, Repo, User}
  alias Flirtual.Data.Plan
  alias Flirtual.Accounts.Login
  alias Flirtual.User.Profile.Prompt

  # Order determines priority of similarity.
  @identifier_fields [
    :id,
    {:profile, :display_name},
    :slug,
    :username,
    {:connections, :uid},
    {:connections, :display_name},
    {:profile, :vrchat},
    {:profile, :vrchat_name},
    {:profile, :discord},
    {:profile, :facetime},
    :email,
    :previous_email,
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

  @doc "Ids of users with an identifier (id, names, emails, connections) matching the search."
  @spec identified_by(String.t()) :: [String.t()]
  def identified_by(value), do: value |> identifier_query() |> Repo.all()

  @doc """
  A page of the ids of users matching the moderator's search, `limit` at a time from `offset`,
  and whether there are more.
  """
  def search(arguments) do
    value = String.trim(arguments.search)

    sort_order =
      if arguments.order == :asc, do: :asc_nulls_first, else: :desc_nulls_last

    query =
      from(user in User, as: :user)
      |> join(:left, [user: user], profile in assoc(user, :profile), as: :profile)
      |> apply_search(@default_search_fields, value, arguments.sort, sort_order)
      |> then(
        &if status = arguments[:status],
          do: where(&1, [user: user], user.status == ^status),
          else: &1
      )
      |> then(&Enum.reduce(arguments.tags, &1, fn tag, query -> where_tag(query, tag) end))

    order =
      if arguments.sort == :similarity,
        do: [desc: :id],
        else: [{sort_order, arguments.sort}, {:desc, :id}]

    ids =
      query
      |> order_by([user], ^order)
      |> limit(^(arguments.limit + 1))
      |> offset(^arguments.offset)
      |> select([user], user.id)
      |> Repo.all()

    {:ok, %{ids: Enum.take(ids, arguments.limit), has_more: length(ids) > arguments.limit}}
  end

  defp where_tag(query, "premium_subscription"),
    do: where(query, ^premium_condition(:subscription))

  defp where_tag(query, "lifetime_premium"), do: where(query, ^premium_condition(:lifetime))

  defp where_tag(query, "promotional_premium"),
    do: where(query, ^premium_condition(:promotional))

  defp where_tag(query, tag), do: where(query, [user: user], ^tag in user.tags)

  defp identifier_query(value) do
    from(user in User, as: :user)
    |> join(:left, [user: user], profile in assoc(user, :profile), as: :profile)
    |> where(^fields_condition(@identifier_fields, value, to_ilike_pattern(value)))
    |> select([user: user], user.id)
  end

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

  defp field_condition({:profile, key}, _term, pattern) do
    dynamic([profile: profile], ilike(field(profile, ^key), ^pattern))
  end

  defp field_condition({:connections, key}, _term, pattern) do
    connections =
      from(connection in Connection,
        where: ilike(field(connection, ^key), ^pattern),
        select: connection.user_id
      )

    dynamic([user: user], user.id in subquery(connections))
  end

  defp field_condition({:prompts, key}, _term, pattern) do
    prompts =
      from(prompt in Prompt,
        where: ilike(field(prompt, ^key), ^pattern),
        select: prompt.profile_id
      )

    dynamic([user: user], user.id in subquery(prompts))
  end

  defp field_condition(key, term, pattern) when is_atom(key) do
    case User.__schema__(:type, key) do
      LegacyShortUUID ->
        case LegacyShortUUID.cast(term) do
          {:ok, value} -> dynamic([user: user], field(user, ^key) == ^value)
          _ -> nil
        end

      :integer ->
        case Integer.parse(term) do
          {value, ""} when value in -2_147_483_648..2_147_483_647 ->
            dynamic([user: user], field(user, ^key) == ^value)

          _ ->
            nil
        end

      _ ->
        dynamic([user: user], ilike(field(user, ^key), ^pattern))
    end
  end

  defp combine(nil, condition, _operator), do: condition
  defp combine(condition, nil, _operator), do: condition
  defp combine(left, right, :and), do: dynamic(^left and ^right)
  defp combine(left, right, :or), do: dynamic(^left or ^right)

  defp fields_condition(fields, term, pattern) do
    Enum.reduce(fields, nil, fn field, condition ->
      combine(condition, field_condition(field, term, pattern), :or)
    end)
  end

  defp biography_condition(pattern) do
    dynamic([profile: profile], ilike(profile.biography, ^pattern))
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
          combine(condition, biography_condition(to_ilike_pattern(term)), :and)
        end)
      end

    all_fields
    |> combine(literal, :or)
    |> combine(biography, :or)
  end

  defp apply_similarity_order(query, fields, value, order) do
    Enum.reduce(fields, query, fn
      {:profile, key}, query ->
        order_by(query, [profile: profile], [
          {^order, fragment("similarity(?, ?)", field(profile, ^key), ^value)}
        ])

      {:connections, key}, query ->
        similarity =
          from(connection in Connection,
            where: connection.user_id == parent_as(:user).id,
            select: max(fragment("similarity(?, ?)", field(connection, ^key), ^value))
          )

        order_by(query, [], [{^order, subquery(similarity)}])

      {:prompts, key}, query ->
        similarity =
          from(prompt in Prompt,
            where: prompt.profile_id == parent_as(:user).id,
            select: max(fragment("similarity(?, ?)", field(prompt, ^key), ^value))
          )

        order_by(query, [], [{^order, subquery(similarity)}])

      key, query when is_atom(key) ->
        if User.__schema__(:type, key) === :string do
          order_by(query, [user: user], [
            {^order, fragment("similarity(?, ?)", field(user, ^key), ^value)}
          ])
        else
          query
        end
    end)
  end

  # A two-letter search filters by country instead of searching: the profile's
  # country or any login region containing the country code.
  defp parse_country(value) do
    if value =~ ~r/^[A-Za-z]{2}$/, do: String.downcase(value)
  end

  defp country_condition(code) do
    region = String.upcase(code)

    logins =
      from(login in Login,
        where: login.user_id == parent_as(:user).id,
        where: login.ip_region == ^region or ilike(login.ip_region, ^"%, #{region}")
      )

    dynamic(
      [profile: profile],
      fragment("?::text = ?", profile.country, ^code) or exists(logins)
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
    do:
      premium_condition(
        dynamic(
          [entitlement],
          entitlement.kind == :subscription and entitlement.store != :promotional
        )
      )

  defp premium_condition(:lifetime),
    do:
      premium_condition(
        dynamic(
          [entitlement],
          entitlement.kind == :one_time and entitlement.store != :promotional
        )
      )

  defp premium_condition(:promotional),
    do: premium_condition(dynamic([entitlement], entitlement.store == :promotional))

  @premium_plans for %Plan{product: "premium", id: id} <- Plan.all(), do: id

  defp premium_condition(condition) do
    entitlements =
      from(entitlement in Entitlement,
        where:
          entitlement.user_id == parent_as(:user).id and entitlement.plan_id in ^@premium_plans and
            (is_nil(entitlement.entitled_until) or
               entitlement.entitled_until > ^DateTime.utc_now()),
        where: ^condition
      )

    dynamic(exists(entitlements))
  end

  defp apply_search(query, _fields, "", _sort, _sort_order), do: query

  defp apply_search(query, fields, value, sort, sort_order) do
    cond do
      date = parse_born_at(value) ->
        where(query, [user: user], user.born_at == ^date)

      code = parse_country(value) ->
        where(query, ^country_condition(code))

      condition = search_condition(fields, value) ->
        query = where(query, ^condition)

        if sort == :similarity,
          do: apply_similarity_order(query, fields, value, sort_order),
          else: query

      true ->
        query
    end
  end
end
