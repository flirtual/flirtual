defmodule Flirtual.Accounts.Changes.SetUpNewUser do
  @moduledoc """
  Sets up an account a sign-up just made: its identifiers, preferences and profile, and the
  checks moderators rely on for its email. `confirmed:` names the contact the sign-up proved,
  `:email` (when there is one) or `:phone`; the `notifications` argument, when the action has
  one, subscribes it to the newsletter.

  An account that's already set up has a slug, so phone sign-in, which makes its account on
  first use, sets up only that one. Other services learn of it from `user_changed`.
  """
  use Ash.Resource.Change

  import Ecto.Changeset, only: [change: 2]

  alias Flirtual.{Flag, Hash, Repo, Talkjs, User}

  @impl true
  def init(options) do
    if options[:confirmed] in [nil, :email, :phone],
      do: {:ok, options},
      else: {:error, "confirmed must be :email or :phone"}
  end

  @impl true
  def change(changeset, options, _context) do
    notifications = Ash.Changeset.get_argument(changeset, :notifications) == true

    Ash.Changeset.after_action(changeset, fn
      _changeset, %{slug: nil} = user ->
        with :ok <- set_up(user.id, options[:confirmed], notifications),
             :ok <- Flirtual.Accounts.user_changed(user.id, authorize?: false),
             do: {:ok, reloaded(user)}

      _changeset, user ->
        {:ok, user}
    end)
  end

  # As set up, keeping what earlier changes put in its metadata, like a sign-in's token.
  defp reloaded(user),
    do: %{Ash.reload!(user, authorize?: false) | __metadata__: user.__metadata__}

  defp set_up(user_id, confirmed, notifications) do
    user = Repo.get!(User, user_id)
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    with {:ok, user} <-
           user
           |> change(%{
             slug: String.downcase(user.id, :ascii) |> String.slice(0..19),
             talkjs_signature: Talkjs.new_user_signature(user.id),
             revenuecat_id: Ecto.UUID.generate(),
             unsubscribe_token: Ecto.UUID.generate(),
             email_confirmed_at: if(confirmed == :email and user.email, do: now),
             phone_confirmed_at: if(confirmed == :phone, do: now)
           })
           |> Repo.update(),
         {:ok, preferences} <- Ecto.build_assoc(user, :preferences) |> Repo.insert(),
         {:ok, _} <-
           Ecto.build_assoc(preferences, :email_notifications, %{newsletter: notifications})
           |> Repo.insert(),
         {:ok, _} <-
           Ecto.build_assoc(preferences, :push_notifications, %{newsletter: notifications})
           |> Repo.insert(),
         {:ok, _} <- Ecto.build_assoc(preferences, :privacy) |> Repo.insert(),
         {:ok, profile} <- Ecto.build_assoc(user, :profile) |> Repo.insert(),
         {:ok, _} <- Ecto.build_assoc(profile, :preferences) |> Repo.insert() do
      check_email(user)
    end
  end

  defp check_email(%User{email: nil}), do: :ok

  defp check_email(%User{} = user) do
    with :ok <- Flag.check_email_flags(user.id, user.email) do
      if Application.get_env(:flirtual, :canary?, false),
        do: :ok,
        else: Hash.check_hash(user.id, "email", user.email)
    end
  end
end
