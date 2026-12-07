defmodule FlirtualWeb.AuthRestTest do
  @moduledoc """
  The links Flirtual emails, over HTTP: resetting a password, confirming an email, and the
  magic link in a deletion reminder. Each token comes from the email it was sent in.
  """
  use ExUnit.Case, async: false
  use Oban.Testing, repo: Flirtual.Repo

  import Flirtual.Test.Accounts
  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Accounts
  alias Flirtual.Accounts.Sessions
  alias Flirtual.Repo

  @endpoint FlirtualWeb.Endpoint
  @password "the old password"
  # Not in Have I Been Pwned, which the leaked-password rule asks.
  @new_password "Ash auth reset 4b1d0c"

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    :ok
  end

  defp post_json(conn \\ build_conn(), path, body) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      conn
      |> put_req_header("content-type", "application/json")
      |> post(path, Jason.encode!(body))
    end)
  end

  # Whom the cookie a response set signs in as, or nil.
  defp last_login_method(user),
    do: Accounts.get_user!(user.id, load: :last_login_method, authorize?: false).last_login_method

  defp signed_in_as(conn) do
    case conn |> recycle() |> get("/api/rest/session") do
      %{status: 200} = session -> json_response(session, 200)["user_id"]
      _ -> nil
    end
  end

  # The token in the link of the last email of `kind` sent to the user.
  defp emailed_token(user, kind) do
    %{args: %{"action_url" => url}} =
      [worker: Flirtual.ObanWorkers.Email, args: %{user_id: user.id, kind: kind}]
      |> all_enqueued()
      |> List.first()

    url |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query() |> Map.fetch!("")
  end

  defp stored(user), do: Accounts.get_user!(user.id, authorize?: false)

  defp error_fields(conn), do: Enum.flat_map(json_response(conn, conn.status)["errors"], & &1["fields"])

  describe "password reset" do
    defp reset_token(user) do
      assert post_json("/api/rest/auth/password-reset", %{email: user.email}).status == 204
      emailed_token(user, "reset_password")
    end

    defp reset(token, password \\ @new_password) do
      post_json("/api/rest/auth/password-reset/confirm", %{
        token: token,
        password: password,
        password_confirmation: password
      })
    end

    # Catches: a reset that leaves the old password working, doesn't sign in or record the
    # login, or leaves a session someone else holds open.
    test "sets the password, signs in here and out everywhere else" do
      user = user!(password: @password)
      elsewhere = session!(user)

      conn = user |> reset_token() |> reset()

      assert {conn.status, signed_in_as(conn), last_login_method(user)} ==
               {200, user.id, "password_reset"}

      assert {Sessions.active?(elsewhere.id, user.id),
              Accounts.PasswordHash.valid?(@new_password, stored(user).password_hash)} == {false, true}
    end

    # Catches: a reset link that works twice, so a leaked email keeps working.
    test "a link resets the password once" do
      user = user!(password: @password)
      token = reset_token(user)
      assert reset(token).status == 200

      conn = reset(token, "Ash auth reset again 77e1")
      assert {conn.status, error_fields(conn)} == {400, ["token"]}
    end

    # Catches: an answer that tells a stranger which emails have accounts.
    test "an unknown email answers as a known one, and sends nothing" do
      assert post_json("/api/rest/auth/password-reset", %{email: "nobody@accounts.test"}).status ==
               204

      assert all_enqueued(worker: Flirtual.ObanWorkers.Email) == []
    end

    # Catches: the password rules skipped on a reset. Short but not leaked, so only the length
    # rule refuses it.
    test "a short password is refused on its field" do
      user = user!(password: @password)
      conn = user |> reset_token() |> reset("Zq7#vB1")

      assert {conn.status, error_fields(conn)} == {400, ["password"]}
    end
  end

  describe "email confirmation" do
    defp confirm(token), do: post_json("/api/rest/auth/email-confirmation/confirm", %{token: token})

    # Catches: a link that doesn't confirm, or doesn't sign in and record the login.
    test "confirms the email and signs in" do
      user = user!(password: @password, email_confirmed_at: nil)
      {:ok, token} = Flirtual.Accounts.Senders.ConfirmEmail.deliver(user)

      conn = confirm(token)

      assert {conn.status, signed_in_as(conn), last_login_method(user),
              is_nil(stored(user).email_confirmed_at)} ==
               {200, user.id, "email_confirmation", false}
    end

    # Catches: a link sent to an earlier address confirming the one that replaced it.
    test "a link for an earlier email doesn't confirm the current one" do
      user = user!(password: @password, email_confirmed_at: nil)
      {:ok, token} = Flirtual.Accounts.Senders.ConfirmEmail.deliver(user)
      Ash.Seed.update!(user, %{email: "elsewhere#{user.id}@accounts.test"})

      assert {confirm(token).status, stored(user).email_confirmed_at} == {400, nil}
    end

    # Catches: anyone able to mail a confirmation link to any account.
    test "sending a new link needs someone signed in" do
      assert post_json("/api/rest/auth/email-confirmation", %{}).status == 401
    end

    # Catches: a resent link that doesn't go out, or goes to the wrong user.
    test "a signed-in user can have a new link sent" do
      user = user!(password: @password)

      conn =
        build_conn()
        |> init_test_session(user_token: session!(user).token)
        |> post_json("/api/rest/auth/email-confirmation", %{})

      assert conn.status == 204
      assert confirm(emailed_token(user, "confirm_email")).status == 200
    end
  end

  describe "magic link" do
    defp magic_token(user) do
      :ok = Oban.Testing.with_testing_mode(:manual, fn ->
        {:ok, _} = Flirtual.Accounts.Email.deliver(user, :deletion_reminder, days: 700)
        :ok
      end)

      %{args: %{"action_url" => url}} =
        [worker: Flirtual.ObanWorkers.Email, args: %{user_id: user.id}]
        |> all_enqueued()
        |> List.first()

      url |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query() |> Map.fetch!("token")
    end

    defp redeem(token), do: post_json("/api/rest/auth/magic-link", %{token: token})

    # Catches: a deletion reminder whose link doesn't sign its user in, or leaves no record of
    # the login.
    test "the link in a deletion reminder signs in" do
      user = user!(password: @password)
      conn = user |> magic_token() |> redeem()

      assert {conn.status, signed_in_as(conn), last_login_method(user)} ==
               {200, user.id, "magic"}
    end

    # Catches: a link that signs in again for whoever finds it later.
    test "a link signs in once" do
      token = magic_token(user!(password: @password))
      assert redeem(token).status == 200

      conn = redeem(token)
      assert {conn.status, error_fields(conn)} == {400, ["token"]}
    end
  end
end
