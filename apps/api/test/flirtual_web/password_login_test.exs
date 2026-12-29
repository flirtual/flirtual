defmodule FlirtualWeb.PasswordLoginTest do
  @moduledoc """
  Signing in with a password over HTTP, and the code it asks for from somewhere new. Turnstile
  and Have I Been Pwned answer from `Req.Test` stubs.
  """
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts
  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{Accounts, Repo}
  alias Flirtual.Accounts.Login

  @endpoint FlirtualWeb.Endpoint
  @password "correct horse battery staple"
  @leaked "password1"

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})

    saved = Application.get_env(:flirtual, :leaked_passwords_req_options)
    on_exit(fn -> Application.put_env(:flirtual, :leaked_passwords_req_options, saved || []) end)

    Application.put_env(:flirtual, :leaked_passwords_req_options,
      plug: {Req.Test, Flirtual.LeakedPasswords}
    )

    # Cloudflare passes only the token "human".
    Req.Test.stub(Flirtual.Turnstile, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      Req.Test.json(conn, %{"success" => URI.decode_query(body)["response"] == "human"})
    end)

    # Have I Been Pwned lists only `@leaked`.
    Req.Test.stub(Flirtual.LeakedPasswords, fn conn ->
      <<_prefix::binary-size(5), suffix::binary>> = :crypto.hash(:sha, @leaked) |> Base.encode16()
      Plug.Conn.send_resp(conn, 200, suffix <> ":3861493\r\n")
    end)

    # Five tries are allowed from each network, so each test signs in from its own.
    %{ip: "198.51.100.#{rem(System.unique_integer([:positive]), 250)}"}
  end

  defp post_json(conn \\ build_conn(), path, body, ip) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      conn
      |> put_req_header("content-type", "application/json")
      |> put_req_header("cf-connecting-ip", ip)
      |> post(path, Jason.encode!(body))
    end)
  end

  defp sign_in(login, password, ip),
    do: post_json("/v2/auth/password", %{login: login, password: password, captcha: "human"}, ip)

  defp current_session(conn) do
    case conn |> recycle() |> get("/v2/session") do
      %{status: 200} = session -> json_response(session, 200)
      _ -> nil
    end
  end

  defp error(conn), do: json_response(conn, conn.status)["errors"] |> hd() |> Map.fetch!("code")

  # A successful sign-in from `ip` before, so signing in from there again needs no code.
  defp trusted!(user, ip) do
    Accounts.record_login!(
      %{user_id: user.id, session_id: session!(user).id, status: :successful, method: :password},
      context: %{ip: ip}
    )
  end

  defp login_statuses(user) do
    import Ecto.Query
    Repo.all(from(login in Login, where: login.user_id == ^user.id, select: login.status))
  end

  # Catches: the password not checked, or checked against the wrong account.
  test "the right password signs in from somewhere known, and a wrong one doesn't", %{ip: ip} do
    user = user!(password: @password)
    trusted!(user, ip)

    wrong = sign_in(user.email, "not it", ip)

    assert {wrong.status, error(wrong), current_session(wrong)} ==
             {401, "invalid_credentials", nil}

    right = sign_in(user.email, @password, ip)

    assert {json_response(right, 200)["id"], current_session(right)["user_id"]} ==
             {user.id, user.id}
  end

  # Catches: bcrypt hashes no longer verified, locking out everyone who hasn't signed in since
  # Argon2id; the sign-in not storing the password again, or storing what it doesn't match; or
  # a wrong password rehashed into the account.
  test "a bcrypt password signs in and is stored again as Argon2id, and a wrong one isn't",
       %{ip: ip} do
    user = user!(password_hash: Bcrypt.hash_pwd_salt(@password))
    trusted!(user, ip)
    stored = fn -> Ash.get!(Accounts.User, user.id, authorize?: false).password_hash end

    assert sign_in(user.email, "not it", ip).status == 401
    assert "$2b$" <> _ = stored.()

    assert current_session(sign_in(user.email, @password, ip))["user_id"] == user.id
    assert "$argon2id$" <> _ = hash = stored.()
    assert Accounts.PasswordHash.valid?(@password, hash)
  end

  # Catches: a username not accepted as the login, as the form offers.
  test "a username signs in as the email does", %{ip: ip} do
    user = user!(password: @password, username: "user#{System.unique_integer([:positive])}")
    trusted!(user, ip)

    assert current_session(sign_in(user.username, @password, ip))["user_id"] == user.id
  end

  # Catches: a stolen password signing in from anywhere; the code not required, or a wrong one
  # accepted; or the waiting login left unverified, or recorded twice.
  test "from somewhere new, it signs in only with the emailed code", %{ip: ip} do
    user = user!(password: @password)

    waiting = sign_in(user.email, @password, ip)

    assert {%{"login_id" => login_id, "email" => email}, nil} =
             {json_response(waiting, 200), current_session(waiting)}

    assert email == user.email

    wrong = post_json("/v2/auth/password/verify", %{login_id: login_id, code: "000000"}, ip)
    assert {error(wrong), current_session(wrong)} == {"verification_invalid_code", nil}

    code = Accounts.get_sign_in_code!(login_id).code
    verified = post_json("/v2/auth/password/verify", %{login_id: login_id, code: code}, ip)

    assert {current_session(verified)["user_id"], login_statuses(user)} ==
             {user.id, [:successful]}
  end

  # Catches: a used code still signing in, so an intercepted one replays while it lasts.
  test "a code signs in once", %{ip: ip} do
    user = user!(password: @password)
    %{"login_id" => login_id} = json_response(sign_in(user.email, @password, ip), 200)
    body = %{login_id: login_id, code: Accounts.get_sign_in_code!(login_id).code}

    first = post_json("/v2/auth/password/verify", body, ip)
    again = post_json("/v2/auth/password/verify", body, ip)

    assert {current_session(first)["user_id"], again.status, error(again)} ==
             {user.id, 400, "verification_invalid_code"}
  end

  # Catches: the warning lost, on either way in: the session is all the app has to show it.
  test "a leaked password still signs in, and its session says so", %{ip: ip} do
    user = user!(password: @leaked)
    trusted!(user, ip)
    other = user!(password: @leaked)

    direct = sign_in(user.email, @leaked, ip)
    %{"login_id" => login_id} = json_response(sign_in(other.email, @leaked, ip), 200)

    verified =
      post_json(
        "/v2/auth/password/verify",
        %{login_id: login_id, code: Accounts.get_sign_in_code!(login_id).code},
        ip
      )

    assert {current_session(direct)["leaked_password"],
            current_session(verified)["leaked_password"]} == {true, true}

    trusted!(other, ip)
    safe = user!(password: @password)
    trusted!(safe, ip)
    assert current_session(sign_in(safe.email, @password, ip))["leaked_password"] == false
  end

  # Catches: guessing never limited, or limited without forgetting the account's devices, so
  # whoever has the password next signs in without a code.
  test "a sixth try in fifteen minutes is refused, and the next sign-in needs a code",
       %{ip: ip} do
    user = user!(password: @password)
    trusted!(user, ip)

    for _ <- 1..5, do: sign_in(user.email, "not it", ip)
    limited = sign_in(user.email, @password, ip)
    assert {limited.status, error(limited)} == {429, "login_rate_limit"}

    assert %{"login_id" => _} = json_response(sign_in(user.email, @password, "203.0.113.9"), 200)
  end

  defp sign_in_from(user, password, ip, {region, country}) do
    Oban.Testing.with_testing_mode(:manual, fn ->
      build_conn()
      |> put_req_header("content-type", "application/json")
      |> put_req_header("cf-connecting-ip", ip)
      |> put_req_header("cf-region", region)
      |> put_req_header("cf-ipcountry", country)
      |> post(
        "/v2/auth/password",
        Jason.encode!(%{login: user.email, password: password, captcha: "human"})
      )
    end)
  end

  # Catches: a code asked for in a known region or address, a Tor exit trusted, or regions still
  # trusted after a lockout.
  test "known regions and addresses skip the code, but Tor exits don't",
       %{ip: ip} do
    seen = user!(password: @password, regions: ["Ontario, CA"])

    assert json_response(sign_in_from(seen, @password, ip, {"Ontario", "CA"}), 200)["id"] ==
             seen.id

    assert %{"login_id" => _} =
             json_response(sign_in_from(seen, @password, "203.0.113.7", {"Quebec", "CA"}), 200)

    returning = user!(password: @password)

    for address <- ["203.0.113.40", "203.0.113.20"] do
      Ash.Seed.seed!(Login, %{user_id: returning.id, status: :successful, ip_address: address})
    end

    assert {sign_in_from(returning, @password, "203.0.113.40", {"Texas", "T1"})
            |> json_response(200)
            |> Map.has_key?("login_id"),
            sign_in_from(returning, @password, "203.0.113.20", {"Texas", "US"})
            |> json_response(200)
            |> Map.get("id")} == {true, returning.id}

    for _ <- 1..5, do: sign_in_from(seen, "not it", ip, {"Ontario", "CA"})

    assert {%{"login_id" => _}, []} =
             {json_response(sign_in_from(seen, @password, "203.0.113.8", {"Ontario", "CA"}), 200),
              Ash.get!(Accounts.User, seen.id, authorize?: false).regions}
  end

  # Catches: the attempt recorded as whoever is still signed in, which the login's policy refuses,
  # so a wrong password, or one from somewhere new, is an error.
  test "someone still signed in can sign in again" do
    user = user!(password: @password)

    [wrong, new_place] =
      for password <- ["wrong", @password] do
        build_conn()
        |> init_test_session(user_token: session!(user).token)
        |> post_json(
          "/v2/auth/password",
          %{login: user.email, password: password, captcha: "human"},
          "203.0.113.61"
        )
      end

    assert {wrong.status, error(wrong)} == {401, "invalid_credentials"}
    assert %{"login_id" => _} = json_response(new_place, 200)
  end

  # Catches: Turnstile not asked, so a bot can guess at its own pace.
  test "a sign-in that fails Turnstile is refused", %{ip: ip} do
    user = user!(password: @password)
    trusted!(user, ip)

    conn =
      post_json(
        "/v2/auth/password",
        %{login: user.email, password: @password, captcha: "bot"},
        ip
      )

    assert {conn.status, error(conn), current_session(conn)} == {400, "turnstile_invalid", nil}
  end

  test "password sign-in is refused while email login is off", %{ip: ip} do
    features = Application.get_env(:flirtual, :features)
    on_exit(fn -> Application.put_env(:flirtual, :features, features) end)
    Application.put_env(:flirtual, :features, Keyword.put(features, :login, ["google"]))

    conn = sign_in("someone@example.com", @password, ip)
    assert {conn.status, error(conn)} == {403, "email_login_disabled"}
  end
end
