defmodule Flirtual.Test.Accounts do
  @moduledoc "Users as signup leaves them: with their preferences, privacy and notification rows."

  alias Flirtual.Accounts.Sessions
  alias Flirtual.{Repo, User}
  alias Flirtual.User.{Preferences, Profile}

  @doc "Inserts a user, each identity unique. `password` sets one; any other key is a user field."
  def user!(attrs \\ []) do
    {password, attrs} = Keyword.pop(attrs, :password)
    n = System.unique_integer([:positive])

    Repo.insert!(
      struct!(
        %User{
          email: "user#{n}@accounts.test",
          slug: "user#{n}",
          password_hash: password && Argon2.hash_pwd_salt(password),
          preferences: %Preferences{
            email_notifications: %Preferences.EmailNotifications{},
            push_notifications: %Preferences.PushNotifications{},
            privacy: %Preferences.Privacy{}
          },
          profile: %Profile{preferences: %Profile.Preferences{}}
        },
        attrs
      )
    )
  end

  @doc "Bans the user as moderation leaves them: the timestamp and the status tied to it."
  def ban!(%User{id: id}) do
    {:ok, uuid} = Ecto.UUID.dump(Flirtual.LegacyShortUUID.decode!(id))

    Repo.query!(
      "update users set banned_at = now(), moderation_status = 'banned' where id = $1",
      [uuid]
    )

    Repo.get!(User, id)
  end

  @doc "Starts a signed-in session for the user; its `token` goes in the cookie as `user_token`."
  def session!(%User{} = user) do
    {:ok, token, claims} = Sessions.start(user.id)
    %{Sessions.to_legacy(claims, user) | token: token}
  end
end
