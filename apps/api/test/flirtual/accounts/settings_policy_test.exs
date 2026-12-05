defmodule Flirtual.Accounts.SettingsPolicyTest do
  # Who may change account settings, from the Bodyguard rules they replace: preferences,
  # privacy and notifications were the profile's `:update` (its owner only), and email,
  # password and deactivation the user's `:update` (its owner, unless banned). Neither let
  # moderators or admins in, and a deactivated account could still reach all of them.
  use ExUnit.Case, async: false

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Accounts.{EmailNotifications, Preferences, Privacy, PushNotifications, User}
  alias Flirtual.Repo
  alias Flirtual.Test.Accounts, as: Fixtures

  # Not in Have I Been Pwned, which the leaked-password rule asks.
  @new_password "Ash accounts settings 7f3c9e"

  @writes [
    {Preferences, :update},
    {Preferences, :dismiss},
    {Privacy, :update},
    {EmailNotifications, :update},
    {PushNotifications, :update},
    {User, :update_email},
    {User, :update_password},
    {User, :deactivate},
    {User, :reactivate}
  ]

  @inputs %{
    dismiss: %{key: "notice"},
    update_email: %{email: "new@accounts.test"},
    update_password: %{password: @new_password, password_confirmation: @new_password}
  }

  setup do
    :ok = Sandbox.checkout(Repo)
    %{owner: Fixtures.user!()}
  end

  defp allowed(owner_id, actor) do
    Map.new(@writes, fn {resource, action} = write ->
      record = Ash.get!(resource, owner_id, authorize?: false)
      {write, Ash.can?({record, action, Map.get(@inputs, action, %{})}, actor)}
    end)
  end

  defp all(allowed?), do: Map.new(@writes, &{&1, allowed?})

  # Bug: a policy comparing the actor with the wrong key (the row's own id, not its user's).
  test "the owner may change every setting", %{owner: owner} do
    assert allowed(owner.id, owner) == all(true)
  end

  # Bug: requiring an active account, which locks a deactivated one out of reactivating.
  test "a deactivated owner still may", %{owner: owner} do
    owner = Repo.update!(Ecto.Changeset.change(owner, deactivated_at: ~U[2026-12-01 00:00:00Z]))
    assert allowed(owner.id, owner) == all(true)
  end

  # Bug: dropping the ban rule, so a banned account changes its email or password.
  test "a banned owner may not", %{owner: owner} do
    owner = Repo.update!(Ecto.Changeset.change(owner, banned_at: ~U[2026-12-01 00:00:00Z]))
    assert allowed(owner.id, owner) == all(false)
  end

  # Bug: a write policy with no owner filter at all.
  test "another user may not", %{owner: owner} do
    assert allowed(owner.id, Fixtures.user!()) == all(false)
  end

  # Bug: reusing the read rule, under which moderators see every user's settings, for writes.
  test "a moderator may not", %{owner: owner} do
    assert allowed(owner.id, Fixtures.user!(tags: [:moderator])) == all(false)
  end

  # Bug: an admin override that today's rules don't have.
  test "an admin may not", %{owner: owner} do
    assert allowed(owner.id, Fixtures.user!(tags: [:admin])) == all(false)
  end

  # Bug: a rule like `user_id == ^actor(:id)` passing when both sides are nil.
  test "no one signed in may not", %{owner: owner} do
    assert allowed(owner.id, nil) == all(false)
  end
end
