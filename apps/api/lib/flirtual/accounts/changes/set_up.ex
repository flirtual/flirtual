defmodule Flirtual.Accounts.Changes.SetUp do
  @moduledoc """
  Sets up the account a sign-up makes: gives it its identifiers, marks the contact the sign-up
  proved (`confirmed:`, `:email` or `:phone`) confirmed, creates its preferences and profile,
  subscribing it to the newsletter when the `notifications` argument says so, and runs the
  checks moderators rely on for its email.
  """
  use Ash.Resource.Change

  alias Flirtual.{Flag, Moderation, Talkjs}

  @impl true
  def init(options) do
    if options[:confirmed] in [nil, :email, :phone],
      do: {:ok, options},
      else: {:error, "confirmed must be :email or :phone"}
  end

  @impl true
  def change(changeset, options, _context) do
    newsletter = %{newsletter: Ash.Changeset.get_argument(changeset, :notifications) == true}

    changeset
    # Once defaults are applied, so a new account has its id.
    |> Ash.Changeset.before_action(&identify(&1, options[:confirmed]))
    # The account's own rows, part of the sign-up already authorized.
    |> Ash.Changeset.manage_relationship(
      :preferences,
      %{email_notifications: newsletter, push_notifications: newsletter},
      type: :create,
      authorize?: false
    )
    |> Ash.Changeset.manage_relationship(:profile, %{}, type: :create, authorize?: false)
    |> Ash.Changeset.after_action(fn _changeset, user ->
      with :ok <- check_email(user), do: {:ok, user}
    end)
  end

  defp identify(changeset, confirmed) do
    id = Ash.Changeset.get_attribute(changeset, :id)
    email = Ash.Changeset.get_attribute(changeset, :email)
    now = DateTime.utc_now(:second)

    Ash.Changeset.force_change_attributes(changeset, %{
      slug: String.downcase(id, :ascii) |> String.slice(0..19),
      talkjs_signature: Talkjs.new_user_signature(id),
      revenuecat_id: Ash.UUID.generate(),
      unsubscribe_token: Ash.UUID.generate(),
      email_confirmed_at: if(confirmed == :email and email, do: now),
      phone_confirmed_at: if(confirmed == :phone, do: now)
    })
  end

  defp check_email(%{email: nil}), do: :ok

  defp check_email(user) do
    with :ok <- Flag.check_email_flags(user.id, user.email) do
      if Application.get_env(:flirtual, :canary?, false),
        do: :ok,
        else: Moderation.check_hash(user.id, "email", user.email)
    end
  end
end
