defmodule Flirtual.User do
  use Flirtual.Schema
  use Flirtual.Policy.Target, policy: Flirtual.User.Policy

  require Flirtual.Utilities
  import Flirtual.Utilities

  import Ecto.Changeset
  import Ecto.Query
  import Flirtual.Utilities

  alias Ecto.Changeset

  alias Flirtual.{
    AgeVerification,
    Connection,
    Discord,
    Flag,
    Hash,
    LegacyShortUUID,
    # Languages,
    ModerationEvent,
    ObanWorkers,
    Repo,
    Entitlement,
    Report,
    Talkjs,
    User
  }

  alias Flirtual.Data.{BanReason, Country, Locale, Plan}

  alias Flirtual.User.Profile.{Block, Image, LikesAndPasses, Prompt}
  alias Flirtual.User.{Login, Profile, Relationship}

  @tags [
    :admin,
    :moderator,
    :beta_tester,
    :debugger,
    :verified,
    :legacy_vrlfp,
    :official,
    :review,
    :dob_locked,
    :reminder_670,
    :reminder_700,
    :reminder_723
  ]

  @reminder_tags [
    :reminder_670,
    :reminder_700,
    :reminder_723
  ]
  def reminder_tags, do: @reminder_tags

  @statuses [
    "visible",
    "finished_profile",
    "onboarded",
    "registered"
  ]

  @status_atoms @statuses |> Enum.map(&String.to_atom/1)

  @derive {Inspect,
           only: [
             :id,
             :slug,
             :email
           ]}

  schema "users" do
    field(:email, :string)
    field(:previous_email, :string)
    field(:phone_number, :string)
    field(:previous_phone_number, :string)
    field(:username, :string)
    field(:slug, :string)
    field(:password_hash, :string, redact: true)
    field(:talkjs_id, :string, virtual: true)
    field(:talkjs_token, :string, virtual: true)
    field(:has_password, :boolean, virtual: true)
    field(:talkjs_signature, :string, redact: true)
    field(:listmonk_id, :integer)
    field(:unsubscribe_token, LegacyShortUUID)
    field(:apns_tokens, {:array, :string})
    field(:fcm_tokens, {:array, :string})
    field(:platforms, {:array, :string})
    field(:push_count, :integer)
    field(:rating_prompts, :integer)
    field(:stripe_id, :string)
    field(:chargebee_id, :string)
    field(:revenuecat_id, LegacyShortUUID)
    field(:status, Ecto.Enum, values: @status_atoms, default: :registered)
    field(:moderator_message, :string)
    field(:moderator_note, :string)
    field(:tns_discord_in_biography, :utc_datetime)
    field(:likes_count, :integer, default: 0)
    field(:passes_count, :integer, default: 0)
    field(:news, {:array, :string}, default: [])

    field(:password, :string, virtual: true, redact: true)
    field(:relationship, :map, virtual: true)
    field(:age, :integer, virtual: true)
    field(:ban, :map, virtual: true)
    field(:login_locations, {:array, :string}, virtual: true)
    field(:age_verifications, {:array, :map}, virtual: true)
    field(:last_login_method, :string, virtual: true)
    field(:match_count, :integer, virtual: true)
    field(:blocked_by_count, :integer, virtual: true)

    field(:tags, {:array, Ecto.Enum},
      values: @tags,
      default: []
    )

    field(:born_at, :date)
    field(:email_confirmed_at, :utc_datetime)
    field(:phone_confirmed_at, :utc_datetime)
    field(:deactivated_at, :utc_datetime)
    field(:banned_at, :utc_datetime)
    field(:auto_shadowbanned_at, :utc_datetime)
    field(:indef_shadowbanned_at, :utc_datetime)
    field(:warn_shadowbanned_at, :utc_datetime)
    field(:payments_banned_at, :utc_datetime)
    field(:retained_until, :utc_datetime)
    field(:deleted_at, :utc_datetime)
    field(:active_at, :utc_datetime)

    has_many(:connections, Flirtual.Connection)
    has_many(:sessions, Flirtual.User.Session)
    has_many(:passkeys, Flirtual.User.Passkey)

    has_one(:preferences, Flirtual.User.Preferences)
    has_many(:entitlements, Entitlement)
    has_one(:profile, Flirtual.User.Profile)

    timestamps()
  end

  def default_assoc do
    [
      entitlements: Flirtual.Entitlement.default_assoc(),
      connections: Flirtual.Connection.default_assoc(),
      passkeys: Flirtual.User.Passkey.default_assoc(),
      preferences: Flirtual.User.Preferences.default_assoc(),
      profile: Flirtual.User.Profile.default_assoc()
    ]
  end

  def avatar_url(%User{} = user), do: avatar_url(user, "profile")

  def avatar_url(%User{} = user, variant) when is_binary(variant) do
    Enum.at(user.profile.images, 0)
    |> Image.url(variant)
  end

  def url(%User{} = user, :id) do
    Application.fetch_env!(:flirtual, :frontend_origin)
    |> URI.merge("/#{user.id}")
  end

  def url(%User{} = user, :slug) do
    Application.fetch_env!(:flirtual, :frontend_origin)
    |> URI.merge("/#{user.slug}")
  end

  def url(%User{} = user) do
    url(user, :id)
  end

  def locale(%User{preferences: %{language: %Locale{enabled: true, id: id}}}), do: id
  def locale(%User{}), do: Locale.default().id

  def display_name(%User{} = user) do
    user.profile[:display_name] || user.slug
  end

  def display_name(%User{id: user_id}, deleted: true) do
    "Deleted " <>
      (:crypto.hash(:sha, user_id)
       |> Base.encode16(case: :lower)
       |> String.slice(0..8))
  end

  def pronouns(_) do
    %{
      subjective: "they",
      objective: "them",
      possessive_adjective: "their",
      possessive_pronoun: "theirs",
      reflexive: "themself"
    }
  end

  def update_status(%User{} = user) do
    user = Repo.preload(user, User.default_assoc())
    new_status = get_status(user)

    hidden? = user.status == :visible and new_status != :visible

    if hidden? or not is_nil(user.banned_at) or not is_nil(user.deactivated_at),
      do: Flirtual.Chat.disconnect(user.id)

    with {:ok, updated} <- user |> change(%{status: new_status}) |> Repo.update() do
      if user.status == :visible != (new_status == :visible),
        do: Flirtual.Chat.visibility_changed(user.id)

      {:ok, updated}
    end
  end

  def get_status(%User{} = user) do
    cond do
      visible?(user) -> :visible
      finished_profile?(user) -> :finished_profile
      onboarded?(user) -> :onboarded
      true -> :registered
    end
  end

  def onboarded?(%User{} = user) do
    %{profile: profile} = user

    not is_nil(user.born_at) and
      not Enum.empty?(Profile.reject_pronouns(profile.genders)) and
      (not Flirtual.Features.vr_tags?() or not Enum.empty?(profile.games)) and
      not Enum.empty?(
        profile.interests ++
          if(Flirtual.Features.custom_interests?(), do: profile.custom_interests, else: [])
      ) and
      not Enum.empty?(profile.preferences.genders)
  end

  def finished_profile?(%User{} = user) do
    %{profile: profile} = user

    onboarded?(user) and
      not is_nil(profile.display_name) and
      not is_nil(profile.biography) and String.length(profile.biography) >= 48 and
      not Enum.empty?(profile.images)
  end

  def contact_confirmed?(%User{} = user),
    do: not is_nil(user.email_confirmed_at) or not is_nil(user.phone_confirmed_at)

  def visible?(%User{} = user) do
    finished_profile?(user) and
      contact_confirmed?(user) and
      is_nil(user.banned_at) and
      is_nil(user.auto_shadowbanned_at) and
      is_nil(user.indef_shadowbanned_at) and
      is_nil(user.warn_shadowbanned_at) and
      is_nil(user.deactivated_at) and
      is_nil(user.deleted_at)
  end

  def preview(%User{} = user) do
    %{
      id: user.id,
      name: display_name(user),
      age: get_years_since(user.born_at),
      dark: user.preferences.theme === :dark,
      avatar_url: avatar_url(user, "profile"),
      tags:
        [
          if(user.preferences.privacy.country === :everyone and user.profile.country,
            do: user.profile.country,
            else: nil
          )
          | Profile.normalize_aliases(
              user.profile.genders ++ user.profile.sexualities ++ user.profile.interests
            )
        ]
        |> Enum.reject(&is_nil/1)
        |> Enum.map(&%{id: &1.id, type: &1.__struct__.file()})
    }
  end

  def blocked?(%User{} = user, %User{} = target) do
    Block.exists?(user: user, target: target)
  end

  def blocked?(user_id, target_id) do
    Block.exists?(user_id: user_id, target_id: target_id)
  end

  def time_diff(%User{} = user, %User{} = target) do
    case {user.profile.timezone, target.profile.timezone} do
      {nil, _} ->
        nil

      {_, nil} ->
        nil

      {user_tz, target_tz} ->
        timezone_offset(target_tz) - timezone_offset(user_tz)
    end
  end

  def time_diff(user_id, target_id) do
    timezones =
      Repo.all(
        from p in Profile,
          where: p.user_id in ^[user_id, target_id],
          select: {p.user_id, p.timezone}
      )
      |> Map.new()

    case {timezones[user_id], timezones[target_id]} do
      {nil, _} ->
        nil

      {_, nil} ->
        nil

      {user_tz, target_tz} ->
        timezone_offset(target_tz) - timezone_offset(user_tz)
    end
  end

  @miles_countries ~w(us gb lr mm)
  @miles_buckets [50, 100, 250, 500, 1000]
  @km_buckets [100, 250, 500, 1000, 1500, 2000]

  @miles_max 4000
  @km_max 6500

  defp round_to_nearest(value, [last]), do: if(value >= last, do: :max, else: last)

  defp round_to_nearest(value, [a, b | rest]) do
    if value <= (a + b) / 2, do: a, else: round_to_nearest(value, [b | rest])
  end

  defp format_distance(meters, %Country{id: country}) when country in @miles_countries do
    mi = meters / 1609.34

    if mi > @miles_max do
      nil
    else
      case round_to_nearest(mi, @miles_buckets) do
        :max -> "#{List.last(@miles_buckets)}mi+"
        50 -> "<50mi"
        n -> "~#{n}mi"
      end
    end
  end

  defp format_distance(meters, _) do
    km = meters / 1000

    if km > @km_max do
      nil
    else
      case round_to_nearest(km, @km_buckets) do
        :max -> "#{List.last(@km_buckets)}km+"
        100 -> "<100km"
        n -> "~#{n}km"
      end
    end
  end

  def distance(%User{profile: %{longitude: lon1, latitude: lat1, country: country}}, %User{
        profile: %{longitude: lon2, latitude: lat2}
      })
      when is_number(lon1) and is_number(lat1) and is_number(lon2) and is_number(lat2) do
    Distance.GreatCircle.distance({lon1, lat1}, {lon2, lat2})
    |> format_distance(country)
  end

  def distance(%User{}, %User{}), do: nil

  def distance(user_id, target_id) do
    data =
      Repo.all(
        from p in Profile,
          where: p.user_id in ^[user_id, target_id],
          select: {p.user_id, p.longitude, p.latitude, p.country}
      )
      |> Map.new(fn {id, lon, lat, country} -> {id, {lon, lat, country}} end)

    with {lon1, lat1, country} when is_number(lon1) and is_number(lat1) <- data[user_id],
         {lon2, lat2, _} when is_number(lon2) and is_number(lat2) <- data[target_id] do
      Distance.GreatCircle.distance({lon1, lat1}, {lon2, lat2})
      |> format_distance(country)
    else
      _ -> nil
    end
  end

  def relationship(%User{} = user, %User{} = target) do
    Relationship.get(user, target)
  end

  def with_relationship(
        %User{
          relationship: %Relationship{
            user_id: user_id
          }
        } = user,
        %User{
          id: user_id
        }
      ),
      do: user

  def with_relationship(%User{} = user, nil) do
    user
    |> Map.put(:relationship, nil)
  end

  def with_relationship(%User{} = user, %User{} = target) do
    user
    |> Map.put(:relationship, relationship(target, user))
  end

  def matched?(%User{} = user, %User{} = target) do
    LikesAndPasses.match_exists?(user: user, target: target)
  end

  def changeset(user, attrs, options \\ []) do
    user
    |> cast(attrs, [
      :born_at,
      :slug,
      :tns_discord_in_biography
    ])
    |> validate_required(Keyword.get(options, :required, []))
    |> validate_change(:born_at, fn _, born_at ->
      cond do
        not is_nil(user.born_at) and :dob_locked in user.tags ->
          %{born_at: "already_set"}

        Date.compare(born_at, Date.new!(1901, 1, 3)) === :lt ->
          %{born_at: "invalid_age"}

        Date.compare(born_at, Date.add(Date.utc_today(), -367)) === :gt ->
          %{born_at: "invalid_age"}

        underage?(born_at) === :maybe ->
          %{born_at: "ambiguous_age"}

        underage?(born_at) === true and AgeVerification.passed?(user.id) ->
          %{born_at: "ambiguous_age"}

        true ->
          %{}
      end
    end)
    |> validate_unique_slug()
  end

  def underage?(born_at) do
    turns_18_utc =
      skip_invalid_leap_day(born_at.year + 18, born_at.month, born_at.day)
      |> DateTime.new!(~T[00:00:00], "Etc/UTC")

    hours = DateTime.diff(turns_18_utc, DateTime.utc_now(), :hour)

    cond do
      # Users under 18 in all timezones are suspended automatically.
      hours >= 12 -> true
      # Users over 18 in all timezones are allowed.
      hours <= -14 -> false
      # Users who may be under or over 18 get an error, but are not suspended.
      true -> :maybe
    end
  end

  def get(id) when is_uid(id) do
    User |> where(id: ^id) |> preload(^default_assoc()) |> Repo.one()
  end

  def get(chargebee_id: chargebee_id) when is_binary(chargebee_id) do
    User |> where(chargebee_id: ^chargebee_id) |> preload(^default_assoc()) |> Repo.one()
  end

  def get(revenuecat_id: revenuecat_id) when is_binary(revenuecat_id) do
    User |> where(revenuecat_id: ^revenuecat_id) |> preload(^default_assoc()) |> Repo.one()
  end

  def get(_), do: nil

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

        if sort === "similarity",
          do: apply_similarity_order(query, fields, value, sort_order),
          else: query

      true ->
        query
    end
  end

  defmodule Search do
    use Flirtual.EmbeddedSchema

    @optional [
      :search,
      :status,
      :tags,
      :sort,
      :order,
      :limit,
      :before,
      :after
    ]

    embedded_schema do
      field(:search, :string, default: "")
      field(:status, :string)
      field(:tags, {:array, :string})

      field(:sort, :string, default: "created_at")
      field(:order, :string, default: "desc")

      # Pagination options.
      field(:limit, :integer, default: 10)
      field(:page, :integer, default: 1)
    end

    def changeset(value, _, _) do
      value
      |> validate_number(:limit, greater_than_or_equal_to: 1, less_than_or_equal_to: 100)
    end
  end

  def paginate(query, page, size) do
    query
    |> limit(^size)
    |> offset(^size * (^page - 1))
  end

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

  # IDs of users with an identifier matching the search.
  def identifier_query(value) do
    from(user in User, as: :user)
    |> join(:left, [user: user], profile in assoc(user, :profile), as: :profile)
    |> where(^fields_condition(@identifier_fields, value, to_ilike_pattern(value)))
    |> select([user: user], user.id)
  end

  def search(attrs) do
    attrs =
      Map.update(attrs, "tags", [], fn tags ->
        case tags do
          nil -> []
          tags when is_binary(tags) -> String.split(tags, ",", trim: true)
          tags when is_list(tags) -> tags
          _ -> []
        end
      end)

    Repo.transaction(fn ->
      with {:ok, attrs} <- Search.apply(attrs),
           value when is_binary(value) <-
             attrs
             |> Map.get(:search, "")
             |> String.trim(),
           sort_order = if(attrs.order === "asc", do: :asc_nulls_first, else: :desc_nulls_last),
           query <-
             from(user in User, as: :user)
             |> join(:left, [user: user], profile in assoc(user, :profile), as: :profile),
           query <- apply_search(query, @default_search_fields, value, attrs.sort, sort_order),
           query <-
             (case attrs.status do
                status when status in @statuses ->
                  where(query, [user: user], user.status == ^attrs.status)

                _ ->
                  query
              end),
           query <-
             (case attrs.tags do
                tags when is_list(tags) ->
                  Enum.reduce(tags, query, fn
                    "premium_subscription", query ->
                      where(query, ^premium_condition(:subscription))

                    "lifetime_premium", query ->
                      where(query, ^premium_condition(:lifetime))

                    "promotional_premium", query ->
                      where(query, ^premium_condition(:promotional))

                    tag, query ->
                      where(query, [user: user], ^tag in user.tags)
                  end)

                _ ->
                  query
              end),
           order = [{:desc, :id}],
           order =
             (case attrs.sort do
                "similarity" ->
                  order

                _ ->
                  Keyword.put(order, sort_order, String.to_existing_atom(attrs.sort))
              end),
           entries when is_list(entries) <-
             query
             |> order_by([user], ^order)
             |> paginate(attrs.page, attrs.limit)
             |> select([user], user.id)
             |> Repo.all() do
        %{
          entries: entries,
          metadata: %{
            page: attrs.page,
            limit: attrs.limit
          }
        }
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def search(_, _), do: []

  def add_tag(user_id, tag) when is_atom(tag) do
    User
    |> where([u], u.id == ^user_id)
    |> where([u], fragment("NOT ? @> ARRAY[?]::citext[]", u.tags, ^to_string(tag)))
    |> Repo.update_all(push: [tags: to_string(tag)])
  end

  def remove_tag(user_id, tag) when is_atom(tag) do
    User
    |> where([u], u.id == ^user_id)
    |> Repo.update_all(pull: [tags: to_string(tag)])
  end

  def banned_underage?(%User{banned_at: nil}), do: false

  def banned_underage?(%User{id: user_id}),
    do: ModerationEvent.active_reason_id(user_id, :banned) === "underage"

  def banned_underage?(_), do: false

  def suspend(
        %User{} = user,
        %BanReason{} = reason,
        message,
        %User{} = moderator,
        options \\ []
      ) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    automatic = Keyword.get(options, :automatic)
    {automatic?, automatic_details} = automatic_details(automatic)

    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{banned_at: now})
             |> Repo.update(),
           {:ok, _} <-
             ModerationEvent.create(:banned, %{
               user: user,
               moderator: if(automatic?, do: nil, else: moderator),
               reason: reason,
               message: if(automatic?, do: nil, else: message),
               automatic: automatic?,
               details: automatic_details
             }),
           {_, _} <-
             ModerationEvent.review_banned(
               user.id,
               reason.id,
               if(automatic?, do: nil, else: moderator)
             ),
           {:ok, _} <- Report.list(target_id: user.id) |> Report.clear_all(moderator, true),
           {:ok, user} <- User.update_status(user),
           {:ok, _} <- ObanWorkers.update_user(user.id, [:search_index, :listmonk, :talkjs]),
           User.Email.deliver(user, :suspended, reason, message) do
        Discord.deliver_webhook(:suspended,
          user: user,
          moderator: moderator,
          reason: reason,
          message: message || User.Email.ban_reason_details(reason, nil),
          automatic: automatic
        )

        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  defp automatic_details(nil), do: {false, %{}}
  defp automatic_details(:date_of_birth), do: {true, %{source: "date_of_birth"}}

  defp automatic_details({:age_range, payload}),
    do: {true, %{source: "age_range", age_range: payload}}

  defp automatic_details({:age_verification, %{id: id, method: method}}),
    do: {true, %{source: "age_verification", age_verification_id: id, method: method}}

  defp automatic_details(source), do: {true, %{source: inspect(source)}}

  def unsuspend(%User{} = user, %User{} = moderator, options \\ []) do
    automatic = Keyword.get(options, :automatic)
    {automatic?, automatic_details} = automatic_details(automatic)
    actor = if(automatic?, do: nil, else: moderator)

    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{
               banned_at: nil,
               auto_shadowbanned_at: nil,
               indef_shadowbanned_at: nil,
               warn_shadowbanned_at: nil
             })
             |> Repo.update(),
           {:ok, _} <-
             ModerationEvent.create(:unbanned, %{
               user: user,
               moderator: actor,
               automatic: automatic?,
               details: automatic_details
             }),
           {_, _} <- ModerationEvent.revoke(user.id, [:banned, :indef_shadowbanned], actor),
           {:ok, user} <- User.update_status(user),
           {:ok, _} <-
             ObanWorkers.update_user(user.id, [
               :search_index,
               :listmonk,
               :compute_queue,
               :talkjs
             ]),
           :ok <-
             Discord.deliver_webhook(:unsuspended,
               user: user,
               moderator: moderator,
               automatic: automatic
             ) do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def indef_shadowban(%User{} = user, %User{} = moderator) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{indef_shadowbanned_at: now})
             |> Repo.update(),
           {:ok, _} <-
             ModerationEvent.create(:indef_shadowbanned, %{user: user, moderator: moderator}),
           {:ok, user} <- User.update_status(user),
           {:ok, _} <-
             ObanWorkers.update_user(user.id, [
               :search_index,
               :listmonk,
               :compute_queue,
               :talkjs
             ]),
           :ok <-
             Discord.deliver_webhook(:indef_shadowbanned,
               user: user,
               moderator: moderator
             ) do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def unindef_shadowban(%User{} = user, %User{} = moderator) do
    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{
               auto_shadowbanned_at: nil,
               indef_shadowbanned_at: nil,
               warn_shadowbanned_at: nil
             })
             |> Repo.update(),
           {:ok, _} <-
             ModerationEvent.create(:unindef_shadowbanned, %{user: user, moderator: moderator}),
           {_, _} <- ModerationEvent.revoke(user.id, [:indef_shadowbanned], moderator),
           {:ok, user} <- User.update_status(user),
           {:ok, _} <-
             ObanWorkers.update_user(user.id, [
               :search_index,
               :listmonk,
               :compute_queue,
               :talkjs
             ]),
           :ok <-
             Discord.deliver_webhook(:unindef_shadowbanned,
               user: user,
               moderator: moderator
             ) do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def payments_ban(%User{} = user, %User{} = moderator) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{payments_banned_at: now})
             |> Repo.update(),
           {:ok, _} <-
             ModerationEvent.create(:payments_banned, %{user: user, moderator: moderator}) do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def payments_unban(%User{} = user, %User{} = moderator) do
    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{payments_banned_at: nil})
             |> Repo.update(),
           {:ok, _} <-
             ModerationEvent.create(:payments_unbanned, %{user: user, moderator: moderator}),
           {_, _} <- ModerationEvent.revoke(user.id, [:payments_banned], moderator) do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def retained?(%User{retained_until: %DateTime{} = until}),
    do: DateTime.after?(until, DateTime.utc_now())

  def retained?(%User{}), do: false

  def retain(%User{} = user, %DateTime{} = until, %User{} = moderator) do
    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{retained_until: DateTime.truncate(until, :second)})
             |> Repo.update(),
           {_, _} <- ModerationEvent.revoke(user.id, [:account_retained], moderator),
           {:ok, _} <-
             ModerationEvent.create(:account_retained, %{
               user: user,
               moderator: moderator,
               details: %{until: DateTime.to_iso8601(until)}
             }) do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def release_retention(%User{} = user, %User{} = moderator) do
    Repo.transaction(fn ->
      with {:ok, user} <- user |> change(%{retained_until: nil}) |> Repo.update(),
           {_, _} <- ModerationEvent.revoke(user.id, [:account_retained], moderator) do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def warn(
        %User{} = user,
        reason,
        message,
        shadowban,
        %User{} = moderator
      ) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{
               moderator_message: message,
               warn_shadowbanned_at: if(shadowban, do: now, else: user.warn_shadowbanned_at)
             })
             |> Repo.update(),
           {:ok, _} <-
             ModerationEvent.create(:warned, %{
               user: user,
               moderator: moderator,
               reason: reason,
               message: message,
               details: %{shadowbanned: shadowban}
             }),
           {_, _} <- ModerationEvent.review_warned(user.id, moderator),
           {:ok, user} <- User.update_status(user),
           {:ok, _} <-
             ObanWorkers.update_user(if(shadowban, do: user.id, else: []), [
               :search_index,
               :talkjs
             ]),
           :ok <-
             Discord.deliver_webhook(:warned,
               user: user,
               moderator: moderator,
               reason: reason,
               message: message,
               shadowbanned: shadowban,
               at: now
             ) do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def revoke_warn(
        %User{} = user,
        %User{} = moderator
      ) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    was_shadowbanned = not is_nil(user.warn_shadowbanned_at)

    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{moderator_message: nil, warn_shadowbanned_at: nil})
             |> Repo.update(),
           {:ok, _} <- maybe_unshadowban(user, was_shadowbanned),
           {:ok, _} <-
             ModerationEvent.create(:warn_revoked, %{user: user, moderator: moderator}),
           {_, _} <- ModerationEvent.revoke(user.id, [:warned], moderator),
           :ok <-
             Discord.deliver_webhook(:warn_revoked,
               user: user,
               moderator: moderator,
               at: now
             ) do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def acknowledge_warn(%User{moderator_message: nil} = user), do: {:ok, user}

  def acknowledge_warn(%User{} = user) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    message = user.moderator_message
    was_shadowbanned = not is_nil(user.warn_shadowbanned_at)

    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{moderator_message: nil, warn_shadowbanned_at: nil})
             |> Repo.update(),
           {:ok, _} <- maybe_unshadowban(user, was_shadowbanned),
           {:ok, _} <-
             ModerationEvent.create(:warn_acknowledged, %{user: user, message: message}),
           {_, _} <- ModerationEvent.acknowledge(user.id, [:warned]),
           :ok <-
             Discord.deliver_webhook(:warn_acknowledged,
               user: user,
               at: now,
               message: message
             ) do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  defp maybe_unshadowban(%User{} = user, true) do
    with {:ok, user} <- User.update_status(user),
         {:ok, _} <- ObanWorkers.update_user(user.id, [:search_index, :talkjs]) do
      {:ok, user}
    end
  end

  defp maybe_unshadowban(%User{} = user, false), do: {:ok, user}

  def add_note(
        %User{} = user,
        message
      ) do
    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{moderator_note: message})
             |> Repo.update() do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def remove_note(%User{} = user) do
    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{moderator_note: nil})
             |> Repo.update() do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def update_platforms(%User{} = user) do
    platforms =
      Login
      |> where(user_id: ^user.id, status: "successful")
      |> where([login], not is_nil(login.platform))
      |> group_by([login], login.platform)
      |> order_by([login], desc: max(login.created_at), asc: login.platform)
      |> select([login], login.platform)
      |> Repo.all()

    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{platforms: platforms})
             |> Repo.update() do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def add_push_token(%User{} = user, :apns, token) do
    if token in user.apns_tokens do
      {:ok, user}
    else
      Repo.transaction(fn ->
        with :ok <- Hash.check_hash(user.id, "APNS token", token),
             {:ok, user} <-
               user
               |> change(%{apns_tokens: user.apns_tokens ++ [token]})
               |> Repo.update(),
             {:ok, _} <-
               if(user.preferences.push_notifications.messages,
                 do: Talkjs.add_push_token(user, :apns, token),
                 else: {:ok, nil}
               ) do
          user
        else
          {:error, reason} -> Repo.rollback(reason)
          reason -> Repo.rollback(reason)
        end
      end)
    end
  end

  def add_push_token(%User{} = user, :fcm, token) do
    if token in user.fcm_tokens do
      {:ok, user}
    else
      Repo.transaction(fn ->
        with :ok <- Hash.check_hash(user.id, "FCM token", token),
             {:ok, user} <-
               user
               |> change(%{fcm_tokens: user.fcm_tokens ++ [token]})
               |> Repo.update(),
             {:ok, _} <-
               if(user.preferences.push_notifications.messages,
                 do: Talkjs.add_push_token(user, :fcm, token),
                 else: {:ok, nil}
               ) do
          user
        else
          {:error, reason} -> Repo.rollback(reason)
          reason -> Repo.rollback(reason)
        end
      end)
    end
  end

  def remove_push_token(%User{} = user, :apns, token) do
    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{apns_tokens: Enum.reject(user.apns_tokens, &(&1 == token))})
             |> Repo.update(),
           {:ok, _} <- Talkjs.remove_push_token(user, :apns, token) do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def remove_push_token(%User{} = user, :fcm, token) do
    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{fcm_tokens: Enum.reject(user.fcm_tokens, &(&1 == token))})
             |> Repo.update(),
           {:ok, _} <- Talkjs.remove_push_token(user, :fcm, token) do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def increment_push_count(%User{} = user) do
    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{push_count: user.push_count + 1})
             |> Repo.update() do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def reset_push_count(%User{} = user) do
    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{push_count: 0})
             |> Repo.update() do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def update_rating_prompts(%User{} = user, attrs) do
    Repo.transaction(fn ->
      with {:ok, user} <-
             user
             |> change(%{rating_prompts: attrs["rating_prompts"]})
             |> Repo.update() do
        user
      else
        {:error, reason} -> Repo.rollback(reason)
        reason -> Repo.rollback(reason)
      end
    end)
  end

  def validate_slug(changeset) do
    changeset
    |> validate_required([:slug])
    |> validate_format(:slug, ~r/^[a-zA-Z0-9_]+$/,
      message: "must only contain letters, numbers, or underscores"
    )
    |> validate_length(:slug, min: 3, max: 20)
  end

  def validate_unique_slug(changeset) do
    changeset
    |> validate_slug()
    |> unsafe_validate_unique(:slug, Repo, query: from(User))
    |> unique_constraint(:slug)
    |> Flag.validate_allowed_slug(:slug)
  end

  @invalid_email "must be a valid email address"

  def validate_email(changeset) do
    changeset =
      changeset
      |> validate_required([:email])
      |> validate_format(:email, ~r/^[^\s]+@[^\s]+$/, message: @invalid_email)
      |> validate_length(:email, max: 254, count: :codepoints, message: @invalid_email)

    if Keyword.has_key?(changeset.errors, :email),
      do: changeset,
      else: validate_change(changeset, :email, &validate_email_idn/2)
  end

  defp validate_email_idn(:email, email) do
    case validate_idn(email) do
      :ok -> []
      {:error, _} -> [email: @invalid_email]
    end
  end

  def validate_idn(address) when is_binary(address) do
    case String.split(address, "@") do
      [_, domain] ->
        try do
          _ = :idna.encode(String.to_charlist(domain))
          :ok
        catch
          _kind, reason -> {:error, {:idna, reason}}
        end

      _ ->
        {:error, {:idna, :invalid_address}}
    end
  end

  def validate_unique_email(changeset) do
    changeset
    |> validate_email()
    |> unsafe_validate_unique(:email, Repo, query: from(User))
    |> unique_constraint(:email)
  end

  def validate_password(changeset) do
    changeset
    |> validate_required([:password])
    |> validate_length(:password, min: 8, max: 72, count: :bytes)
    |> check_for_leaked_password()
  end

  defp check_for_leaked_password(%Changeset{changes: %{password: password}} = changeset) do
    case Application.get_env(:flirtual, :prohibit_leaked_passwords, true) do
      true ->
        password
        |> Flirtual.LeakedPasswords.leaked?()
        |> process_leaked_check(changeset)

      false ->
        changeset
    end
  end

  defp check_for_leaked_password(changeset), do: changeset

  defp process_leaked_check(false, changeset), do: changeset

  defp process_leaked_check(_, changeset) do
    add_error(changeset, :password, "leaked_password")
  end

  def validate_password_confirmation(changeset, options \\ []) do
    message = Keyword.get(options, :message, "password_does_not_match")
    changeset |> validate_confirmation(:password, message: message)
  end

  def put_password(%Changeset{} = changeset), do: put_password(changeset, :password)

  def put_password(%Changeset{} = changeset, field) when is_atom(field) do
    password = get_field(changeset, field)

    changeset
    |> put_password(password)
    |> delete_change(field)
  end

  def put_password(value, password) when is_binary(password) do
    change(value, %{password_hash: Bcrypt.hash_pwd_salt(password)})
  end

  def update_password(%User{} = user, password) do
    with {:ok, user} <-
           user
           |> put_password(password)
           |> Repo.update() do
      {:ok, user}
    end
  end

  @doc """
  A user changeset for changing the email.

  It requires the email to change otherwise an error is added.
  """
  def update_email_changeset(user, attrs) do
    user
    |> cast(attrs, [:email])
    |> validate_unique_email()
    |> put_change(:previous_email, user.email)
    |> put_change(:email_confirmed_at, nil)
  end

  def confirm_email_changeset(user) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    user |> change(email_confirmed_at: now)
  end

  def has_password?(%User{password_hash: password_hash}), do: is_binary(password_hash)
  def has_password?(_), do: false

  @doc """
  Verifies the password.

  If there is no user or the user doesn't have a password, we call
  `Bcrypt.no_user_verify/0` to avoid timing attacks.
  """
  def valid_password?(%User{password_hash: password_hash}, password) do
    valid_password?(password_hash, password)
  end

  def valid_password?(password_hash, password)
      when is_binary(password_hash) and byte_size(password) > 0 do
    Bcrypt.verify_pass(password, password_hash)
  end

  def valid_password?(_, _) do
    Bcrypt.no_user_verify()
    false
  end

  @doc """
  Validates the current password otherwise adds an error to the changeset.
  """
  def validate_current_password(changeset, user, options \\ []) do
    field = Keyword.get(options, :field, :current_password)

    if valid_password?(user, get_field(changeset, field)) do
      changeset
    else
      add_error(changeset, field, "invalid_password")
    end
  end

  def validate_current_password_if_set(changeset, user, options \\ []) do
    if has_password?(user) do
      validate_current_password(changeset, user, options)
    else
      changeset
    end
  end
end

defimpl Jason.Encoder, for: Flirtual.User do
  use Flirtual.Encoder,
    only: [
      :id,
      :email,
      :previous_email,
      :phone_number,
      :previous_phone_number,
      :phone_confirmed_at,
      :slug,
      :age,
      :born_at,
      :has_password,
      :moderator_message,
      :moderator_note,
      :talkjs_signature,
      :apns_tokens,
      :fcm_tokens,
      :platforms,
      :push_count,
      :rating_prompts,
      :news,
      :talkjs_id,
      :talkjs_token,
      :stripe_id,
      :chargebee_id,
      :revenuecat_id,
      :banned_at,
      :ban,
      :login_locations,
      :age_verifications,
      :last_login_method,
      :match_count,
      :blocked_by_count,
      :auto_shadowbanned_at,
      :indef_shadowbanned_at,
      :warn_shadowbanned_at,
      :payments_banned_at,
      :retained_until,
      :deleted_at,
      :email_confirmed_at,
      :deactivated_at,
      :active_at,
      :tags,
      :status,
      # :relationship,
      # :matched,
      # :blocked,
      :entitlements,
      :tns_discord_in_biography,
      :preferences,
      :profile,
      :connections,
      :passkeys,
      :updated_at,
      :created_at
    ]
end

defimpl Swoosh.Email.Recipient, for: Flirtual.User do
  alias Flirtual.User

  def format(%User{} = user) do
    case user.profile[:display_name] do
      nil -> {"", user.email}
      name -> {name, user.email}
    end
  end
end
