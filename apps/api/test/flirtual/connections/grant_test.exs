defmodule Flirtual.Connections.GrantTest do
  @moduledoc "What an account a provider vouched for does, for someone signed in or not."
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Connections, Repo}
  alias Flirtual.Connections.Grant

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    :ok
  end

  defp account(uid), do: %{uid: uid, display_name: "name", email: "#{uid}@google.test"}

  # Catches: signing in as whoever is signed in, or a new account, rather than the one the
  # provider's account is linked to.
  test "signed out, an account linked to someone signs them in" do
    owner = user!()
    {:ok, :linked} = Connections.link_connection(:google, account("g1"), actor: owner)

    assert {:ok, {:signed_in, %{id: id}}} = Grant.resolve(nil, account("g1"), :google)
    assert id == owner.id
  end

  # Catches: an account made for someone who only meant to sign in, as the login page's button
  # would without `signup`; or one made bare, without the preferences and profile every account
  # has, with the newsletter they didn't ask for, or with the email the provider vouched for
  # left unconfirmed.
  test "signed out, an account linked to nobody makes one only when signing up" do
    assert Grant.resolve(nil, account("g2"), :google) == {:error, :connection_no_account}

    assert {:ok, {:signed_up, user}} = Grant.resolve(nil, account("g2"), :google, signup: true)

    assert {:ok, {:signed_in, signed_in}} = Grant.resolve(nil, account("g2"), :google)
    assert {user.email, signed_in.id} == {"g2@google.test", user.id}

    user = Ash.load!(user, [:profile, preferences: :email_notifications], authorize?: false)

    assert {is_nil(user.slug), is_nil(user.email_confirmed_at), is_nil(user.profile),
            user.preferences.email_notifications.newsletter} == {false, false, false, false}
  end

  # Catches: an account made without an email counted as having a confirmed one, which lets it
  # be seen without anyone being able to reach it.
  test "signed out, a provider that gives no email makes an account with nothing confirmed" do
    assert {:ok, {:signed_up, user}} =
             Grant.resolve(nil, %{uid: "d1", display_name: "name", email: nil}, :discord, signup: true)

    assert {user.email, user.email_confirmed_at, user.phone_confirmed_at} == {nil, nil, nil}
  end

  # Catches: someone signed in switched to the account's owner, rather than it being linked
  # to them.
  test "signed in, the account is linked to them" do
    user = user!()

    assert Grant.resolve(user, account("g3"), :google) == {:ok, :linked}
    assert Grant.resolve(user, account("g3"), :google) == {:ok, :already_linked}
  end
end
