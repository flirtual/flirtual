defmodule Flirtual.User do
  use Flirtual.Schema
  use Flirtual.Policy.Target, policy: Flirtual.User.Policy

  import Flirtual.Utilities

  import Ecto.Changeset
  import Ecto.Query
  import Flirtual.Utilities

  alias Ecto.Changeset

  alias Flirtual.{
    Flag,
    Hash,
    LegacyShortUUID,
    # Languages,
    Repo,
    Entitlement,
    Talkjs,
    User
  }

  alias Flirtual.Accounts.PasswordHash
  alias Flirtual.Data.{Country, Locale}

  alias Flirtual.User.Profile.{Block, Image, LikesAndPasses}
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
  def tags, do: @tags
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
      is_nil(user.deactivated_at)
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

        underage?(born_at) === true and Flirtual.Moderation.AgeVerification.passed?(user.id) ->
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

  def get(chargebee_id: chargebee_id) when is_binary(chargebee_id) do
    User |> where(chargebee_id: ^chargebee_id) |> preload(^default_assoc()) |> Repo.one()
  end

  def get(revenuecat_id: revenuecat_id) when is_binary(revenuecat_id) do
    User |> where(revenuecat_id: ^revenuecat_id) |> preload(^default_assoc()) |> Repo.one()
  end

  def get(_), do: nil

  def add_tag(user_id, tag) when is_atom(tag) do
    User
    |> where([u], u.id == ^user_id)
    |> where([u], fragment("NOT ? @> ARRAY[?]::citext[]", u.tags, ^to_string(tag)))
    |> Repo.update_all(push: [tags: to_string(tag)])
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
    changeset
    |> validate_required([:email])
    |> validate_change(:email, fn :email, email ->
      if valid_email?(email), do: [], else: [email: @invalid_email]
    end)
  end

  @doc "Whether an address has a local part and a valid domain, in at most 254 codepoints."
  def valid_email?(email) when is_binary(email) do
    String.match?(email, ~r/^[^\s]+@[^\s]+$/) and length(String.codepoints(email)) <= 254 and
      validate_idn(email) == :ok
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
    |> validate_length(:password, min: 8, max: 256, count: :bytes)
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
    {:ok, hash} = PasswordHash.hash(password)
    change(value, %{password_hash: hash})
  end

  def update_password(%User{} = user, password) do
    with {:ok, user} <-
           user
           |> put_password(password)
           |> Repo.update() do
      {:ok, user}
    end
  end

  def confirm_email_changeset(user) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    user |> change(email_confirmed_at: now)
  end

  def has_password?(%User{password_hash: password_hash}), do: is_binary(password_hash)
  def has_password?(_), do: false

  @doc """
  Verifies the password. Without a user or a password hash, it takes as long and fails, so the
  answer's timing doesn't tell whether the account exists.
  """
  def valid_password?(%User{password_hash: password_hash}, password),
    do: PasswordHash.valid?(password, password_hash)

  def valid_password?(password_hash, password), do: PasswordHash.valid?(password, password_hash)

  @doc """
  Stores a password still hashed with bcrypt again as Argon2id, given that password once it has
  been verified. Leaves the user alone if their password changed in the meantime.
  """
  def rehash_password(%User{password_hash: old_hash} = user, password) do
    if PasswordHash.outdated?(old_hash) do
      {:ok, new_hash} = PasswordHash.hash(password)

      case User
           |> where([user], user.id == ^user.id and user.password_hash == ^old_hash)
           |> Repo.update_all(set: [password_hash: new_hash]) do
        {1, _} -> %{user | password_hash: new_hash}
        {0, _} -> user
      end
    else
      user
    end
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
