defmodule FlirtualWeb.AccountSettingsTest do
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Plug.Test

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Accounts.Sessions
  alias Flirtual.Repo
  alias Flirtual.Test.Accounts, as: Fixtures

  # Not in Have I Been Pwned, which the leaked-password rule asks.
  @new_password "Ash accounts settings 7f3c9e"

  setup do
    :ok = Sandbox.checkout(Repo)
  end

  defp request(method, path, body, session) do
    conn(method, path, body)
    |> init_test_session(%{user_token: session.token})
    |> FlirtualWeb.Router.call(FlirtualWeb.Router.init([]))
  end

  # Bug: the router not handing the action its session, so a password change signs out the
  # very device that made it.
  test "a password changed over REST keeps the session it came from signed in" do
    owner = Fixtures.user!(password: "the old password")
    current = Fixtures.session!(owner)
    other = Fixtures.session!(owner)

    conn =
      Oban.Testing.with_testing_mode(:manual, fn ->
        request(
          :patch,
          "/api/rest/users/#{owner.id}/password",
          %{
            "password" => @new_password,
            "password_confirmation" => @new_password,
            "current_password" => "the old password"
          },
          current
        )
      end)

    assert conn.status == 200

    assert {Sessions.active?(current.id, owner.id), Sessions.active?(other.id, owner.id)} ==
             {true, false}
  end

  # Bug: an AshRest route answering for someone else's settings.
  test "another user's privacy can't be changed over REST" do
    owner = Fixtures.user!()
    other = Fixtures.user!()

    conn =
      request(
        :patch,
        "/api/rest/preferences/#{owner.id}/privacy",
        %{"kinks" => "me"},
        Fixtures.session!(other)
      )

    assert {conn.status, Ash.get!(Flirtual.Accounts.Privacy, owner.id, authorize?: false).kinks} ==
             {404, :everyone}
  end
end
