defmodule Flirtual.Accounts.Changes.SetUp do
  @moduledoc """
  Sets up the account a sign-up makes: gives it its identifiers, creates its preferences and
  profile, subscribing it to the newsletter when the `notifications` argument says so, and runs
  the checks moderators rely on for its email. Which contact the sign-up proved is the action's
  to confirm.
  """
  use Ash.Resource.Change

  alias Flirtual.{Moderation, Talkjs}
  alias Flirtual.Moderation.Screening

  @impl true
  def change(changeset, _options, _context) do
    newsletter = %{newsletter: Ash.Changeset.get_argument(changeset, :notifications) == true}

    changeset
    # Once defaults are applied, so a new account has its id.
    |> Ash.Changeset.before_action(&identify/1)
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

  defp identify(changeset) do
    id = Ash.Changeset.get_attribute(changeset, :id)

    Ash.Changeset.force_change_attributes(changeset, %{
      slug: String.downcase(id, :ascii) |> String.slice(0..19),
      talkjs_signature: Talkjs.new_user_signature(id),
      revenuecat_id: Ash.UUID.generate(),
      unsubscribe_token: Ash.UUID.generate()
    })
  end

  defp check_email(%{email: nil}), do: :ok

  defp check_email(user) do
    with :ok <- Screening.check_email_flags(user.id, user.email) do
      if Application.get_env(:flirtual, :canary?, false),
        do: :ok,
        else: Moderation.check_hash(user.id, "email", user.email)
    end
  end
end
