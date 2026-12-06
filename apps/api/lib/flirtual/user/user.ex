defmodule Flirtual.User do
  use Flirtual.Schema

  import Flirtual.Utilities

  import Ecto.Changeset
  import Ecto.Query
  import Flirtual.Utilities

  alias Ecto.Changeset

  alias Flirtual.{
    LegacyShortUUID,
    # Languages,
    Repo,
    Entitlement,
    Talkjs,
    User
  }

  alias Flirtual.Accounts.PasswordHash
  alias Flirtual.Data.Locale

  alias Flirtual.User.Profile.{Image, LikesAndPasses}
  alias Flirtual.Accounts.Login
  alias Flirtual.User.Profile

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

  def matched?(%User{} = user, %User{} = target) do
    LikesAndPasses.match_exists?(user: user, target: target)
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

defimpl Swoosh.Email.Recipient, for: Flirtual.User do
  alias Flirtual.User

  def format(%User{} = user) do
    case user.profile[:display_name] do
      nil -> {"", user.email}
      name -> {name, user.email}
    end
  end
end
