defmodule Flirtual.Users do
  import Flirtual.Utilities

  import Ecto.Query

  alias Flirtual.{Repo, User}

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

  def count do
    Repo.aggregate(User, :count)
  end
end
