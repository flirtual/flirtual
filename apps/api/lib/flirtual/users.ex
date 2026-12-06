defmodule Flirtual.Users do
  import Flirtual.Utilities

  import Ecto.Query

  alias Flirtual.{
    Discord,
    Flag,
    Moderation,
    Repo,
    User
  }

  alias Flirtual.User.Preferences

  @doc "The user with this id, with `preload`, or nil, as for anything that isn't an id."
  def get(id, preload \\ User.default_assoc())

  def get(id, preload) when is_uid(id) do
    User
    |> where([user], user.id == ^id)
    |> preload(^preload)
    |> Repo.one()
  end

  def get(_id, _preload), do: nil

  def get_by_username(username)
      when is_binary(username) do
    User
    |> where([user], user.username == ^username)
    |> preload(^User.default_assoc())
    |> Repo.one()
  end

  def get_by_slug(slug)
      when is_binary(slug) do
    User
    |> where([user], user.slug == ^slug)
    |> preload(^User.default_assoc())
    |> Repo.one()
  end

  def get_by_email(email)
      when is_binary(email) do
    User
    |> where([user], user.email == ^email)
    |> preload(^User.default_assoc())
    |> Repo.one()
  end

  def get_by_login_and_password(login, password)
      when is_binary(password) do
    user = get_by_username(login) || get_by_email(login)
    if User.valid_password?(user, password), do: User.rehash_password(user, password)
  end

  def get_by_phone(phone_number) when is_binary(phone_number) do
    User
    |> where([user], user.phone_number == ^phone_number)
    |> preload(^User.default_assoc())
    |> Repo.one()
  end

  def get_by_unsubscribe_token(token)
      when is_binary(token) do
    User
    |> where([user], user.unsubscribe_token == ^token)
    |> preload(^User.default_assoc())
    |> Repo.one()
  end

  def get_preferences_by_user_id(user_id)
      when is_binary(user_id) do
    Preferences
    |> where([preferences], preferences.user_id == ^user_id)
    |> preload(^Preferences.default_assoc())
    |> Repo.one()
  end

  def update(%User{} = user, attrs, options \\ []) do
    changeset = User.changeset(user, attrs, options)

    with :ok <- Flag.check_user_slug(user, attrs["slug"]),
         %Ecto.Changeset{valid?: true} <- changeset do
      born_at = Ecto.Changeset.get_change(changeset, :born_at)

      if not is_nil(born_at) and User.underage?(born_at) === true do
        Repo.update(changeset)
        ban_underage(user)
      else
        previous_born_at = user.born_at

        Repo.transaction(fn ->
          with {:ok, user} <- Repo.update(changeset),
               {:ok, user} <- User.update_status(user),
               :ok <- Flirtual.Accounts.user_changed(user.id, authorize?: false),
               :ok <- Flirtual.Profiles.matching_changed(user.id, authorize?: false) do
            if not is_nil(born_at) do
              turns_18_utc =
                skip_invalid_leap_day(born_at.year + 18, born_at.month, born_at.day)
                |> DateTime.new!(~T[00:00:00], "Etc/UTC")

              if DateTime.after?(turns_18_utc, user.created_at) and
                   not Moderation.flag_repeated!(user.id, :flagged_registered_underage, %{
                     born_at: born_at
                   }) do
                Moderation.record_event(:flagged_registered_underage, %{
                  user_id: user.id,
                  details: %{
                    previous_born_at: previous_born_at,
                    born_at: born_at
                  }
                })

                Discord.deliver_webhook(:flagged_registered_underage,
                  user: user,
                  previous_born_at: previous_born_at,
                  born_at: born_at,
                  created_at: user.created_at
                )
              end
            end

            user
          else
            {:error, reason} -> Repo.rollback(reason)
            reason -> Repo.rollback(reason)
          end
        end)
      end
    else
      %Ecto.Changeset{} = changeset -> {:error, changeset}
      {:error, reason} -> {:error, reason}
    end
  end

  defp ban_underage(%User{banned_at: banned_at}) when not is_nil(banned_at),
    do: {:error, {:forbidden, :banned_underage}}

  defp ban_underage(%User{} = user) do
    with {:ok, standing} <- Flirtual.Moderation.get_standing(user.id, actor: user),
         {:ok, _} <-
           Flirtual.Moderation.ban_underage(standing, %{source: "date_of_birth"}, actor: user),
         do: {:error, {:forbidden, :banned_underage}}
  end

  @doc """
  Emails the user a link that confirms their current email. The token holds that email
  (`Flirtual.Accounts.Validations.ConfirmsCurrentEmail`), so it can't confirm a later one.
  """
  def deliver_email_confirmation(%{id: user_id}) do
    user = Ash.get!(Flirtual.Accounts.User, user_id, authorize?: false)
    strategy = AshAuthentication.Info.strategy!(Flirtual.Accounts.User, :confirm_email)
    {sender, options} = strategy.sender

    # The token keeps the fields a changeset changes, and setting the email it already has
    # changes nothing, so it is set from none.
    changeset =
      %{user | email: nil}
      |> Ash.Changeset.new()
      |> Ash.Changeset.force_change_attribute(:email, user.email)

    with {:ok, token} <-
           AshAuthentication.AddOn.Confirmation.confirmation_token(strategy, changeset, user),
         :ok <- sender.send(user, token, options) do
      {:ok, token}
    end
  end

  def add_news(user_ids, news) when is_list(user_ids) and is_binary(news) do
    {count, _} =
      User
      |> where([u], u.id in ^user_ids)
      |> where([u], ^news not in u.news)
      |> Repo.update_all(push: [news: news])

    {:ok, count}
  end

  def remove_news(%User{} = user, news) when is_list(news) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    query =
      from(u in User,
        where: u.id == ^user.id,
        update: [
          set: [
            news:
              fragment(
                "array(select item from unnest(?) with ordinality as t(item, ord) where item <> all(?) order by ord)",
                u.news,
                type(^news, {:array, :string})
              ),
            updated_at: ^now
          ]
        ],
        select: u.news
      )

    case Repo.update_all(query, []) do
      {1, [news]} -> {:ok, %{user | news: news, updated_at: now}}
      {0, _} -> {:error, {:not_found}}
    end
  end

  def count do
    Repo.aggregate(User, :count)
  end
end
