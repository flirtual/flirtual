defmodule Flirtual.Test.Accounts do
  @moduledoc "Users as signup leaves them: with their preferences, privacy and notification rows."

  import Ash.Expr

  require Ash.Query

  alias Flirtual.{Accounts, Repo}
  alias Flirtual.Accounts.{EmailNotifications, Preferences, Privacy, PushNotifications, Sessions}
  alias Flirtual.Accounts.User
  alias Flirtual.Profiles.{Profile, ProfilePreferences}

  @doc """
  Inserts a user, each identity unique, as `reload!/1` gives it. `password` sets one;
  `preferences`, `privacy`, `profile` and `profile_preferences` are maps of those rows' fields;
  `premium` gives them a lifetime plan; `slug` is their profile's; any other key is a user
  field, `nil` included.
  """
  def user!(attrs \\ []) do
    {password, attrs} = Keyword.pop(attrs, :password)
    {slug, attrs} = Keyword.pop(attrs, :slug)
    {rows, attrs} =
      Keyword.split(attrs, [:preferences, :privacy, :profile, :profile_preferences, :premium])
    n = System.unique_integer([:positive])

    fields =
      %{
        email: "user#{n}@accounts.test",
        password_hash: password && Argon2.hash_pwd_salt(password)
      }
      |> Map.merge(Map.new(attrs))
      |> Map.new(fn {key, value} ->
        {key, if(is_nil(value), do: Ash.Seed.keep_nil(), else: value)}
      end)

    %User{id: id} = Ash.Seed.seed!(User, fields)

    Ash.Seed.seed!(Preferences, Map.put(rows[:preferences] || %{}, :user_id, id))

    for resource <- [EmailNotifications, PushNotifications],
        do: Ash.Seed.seed!(resource, %{preferences_id: id})

    Ash.Seed.seed!(Privacy, Map.put(rows[:privacy] || %{}, :preferences_id, id))
    Ash.Seed.seed!(
      Profile,
      Map.merge(%{slug: slug || "user#{n}"}, rows[:profile] || %{}) |> Map.put(:user_id, id)
    )
    Ash.Seed.seed!(ProfilePreferences, Map.put(rows[:profile_preferences] || %{}, :profile_id, id))

    if rows[:premium] do
      Ash.Seed.seed!(Flirtual.Billing.Entitlement, %{
        user_id: id,
        plan_id: "lifetime",
        kind: :one_time,
        store: :promotional
      })
    end

    reload!(%User{id: id})
  end

  @doc """
  The user as it stands, with what an actor carries (`User.actor_load/0`) and its profile,
  read past policies.
  """
  def reload!(%{id: id}),
    do: Accounts.get_user!(id, load: [:profile | User.actor_load()], authorize?: false)

  @doc "The user whose `field` holds `value`, as `reload!/1` gives it, or nil."
  def get_by(field, value) do
    User
    |> Ash.Query.filter(^ref(field) == ^value)
    |> Ash.read_one!(load: [:profile | User.actor_load()], authorize?: false)
  end

  @doc "Bans the user as moderation leaves them: the timestamp and the status tied to it."
  def ban!(%{id: id} = user) do
    {:ok, uuid} = Ecto.UUID.dump(Flirtual.LegacyShortUUID.decode!(id))

    Repo.query!(
      "update users set banned_at = now(), moderation_status = 'banned' where id = $1",
      [uuid]
    )

    reload!(user)
  end

  @doc """
  Starts a signed-in session for the user, as its `id` and `user_id`; its `token` goes in the
  cookie as `user_token`.
  """
  def session!(user) do
    {:ok, token, claims} = Sessions.start(user.id)
    %{id: claims["jti"], user_id: user.id, token: token}
  end
end
