defmodule FlirtualWeb.PhoneLoginTest do
  @moduledoc """
  Signing in with a texted code, over HTTP. Codes are logged rather than texted, and requested
  from the phone strategy directly: the send route checks Turnstile, which only Cloudflare
  answers.
  """
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Flirtual.Test.Accounts
  import Phoenix.ConnTest
  import Plug.Conn

  alias AshAuthentication.Strategy
  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Accounts.Actions.SignInWithPhoneCode
  alias Flirtual.Accounts.{Login, User}
  alias Flirtual.Repo

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})

    saved =
      {Application.get_env(:flirtual, :features), Application.get_env(:flirtual, Flirtual.Notify)}

    on_exit(fn ->
      {features, notify} = saved
      Application.put_env(:flirtual, :features, features)
      Application.put_env(:flirtual, Flirtual.Notify, notify || [])
    end)

    {features, _} = saved
    Application.put_env(:flirtual, :features, Keyword.put(features, :login, ["phone"]))
    Application.put_env(:flirtual, Flirtual.Notify, log_codes: true)

    # Rate limits are counted per number on the node, so each test texts its own.
    %{
      phone:
        "+4474001#{System.unique_integer([:positive]) |> rem(100_000) |> Integer.to_string() |> String.pad_leading(5, "0")}"
    }
  end

  # The code texted to the number, as the strategy logs it in place of sending.
  defp code_for(phone_number) do
    log =
      capture_log(fn ->
        :ok =
          Strategy.action(SignInWithPhoneCode.strategy(), :request, %{"phone_number" => phone_number}, [])
      end)

    [_, code] = Regex.run(~r/SMS code for \S+: (\d{6})/, log)
    code
  end

  defp sign_in(body) do
    build_conn()
    |> put_req_header("content-type", "application/json")
    |> post("/v2/auth/phone/sign-in", Jason.encode!(body))
  end

  defp signed_in_as(conn) do
    case conn |> recycle() |> get("/v2/session") do
      %{status: 200} = session -> json_response(session, 200)["user_id"]
      _ -> nil
    end
  end

  defp error(conn),
    do: json_response(conn, conn.status)["errors"] |> hd() |> Map.take(["code", "fields"])

  defp phone_user!(phone), do: user!(email: nil, phone_number: phone)

  # Catches: a known number that doesn't sign in, a number read as typed rather than parsed,
  # or a login left unrecorded.
  test "a known number signs in", %{phone: phone} do
    user = phone_user!(phone)
    code = code_for(phone)

    "+447400" <> rest = phone
    conn = sign_in(%{phone_number: "+44 7400 " <> rest, code: code, device_id: "phone"})

    assert {conn.status, signed_in_as(conn)} == {200, user.id}

    assert Repo.get_by!(Login, user_id: user.id) |> Map.take([:method, :device_id]) ==
             %{method: "phone", device_id: "phone"}
  end

  # Catches: logging in with an unknown number making an account nobody asked for.
  test "an unknown number is refused when logging in", %{phone: phone} do
    conn = sign_in(%{phone_number: phone, code: code_for(phone)})

    assert {conn.status, error(conn)} ==
             {400, %{"code" => "phone_not_registered", "fields" => ["phone_number"]}}

    assert get_by(:phone_number, phone) == nil
  end

  # Catches: anyone learning whether a number has an account by sending it with a made-up code.
  test "an unknown number with a wrong code is refused for the code", %{phone: phone} do
    conn = sign_in(%{phone_number: phone, code: "000000"})

    assert {conn.status, error(conn)} ==
             {400, %{"code" => "verification_invalid_code", "fields" => ["code"]}}
  end

  # Catches: guessing codes past the limit by writing the number differently each time.
  test "guesses are limited per number, however it's written", %{phone: phone} do
    "+447400" <> rest = phone

    for i <- 1..10 do
      number = if rem(i, 2) == 0, do: phone, else: "+44 7400 " <> rest
      assert sign_in(%{phone_number: number, code: "000000"}).status == 400
    end

    assert sign_in(%{phone_number: "+44 (7400) " <> rest, code: "000000"}).status == 429
  end

  # Catches: a sign-up that makes a bare user row, without the preferences, profile and
  # identifiers every account has, or leaves its number unconfirmed.
  test "an unknown number signs up, as a whole account", %{phone: phone} do
    conn = sign_in(%{phone_number: phone, code: code_for(phone), signup: true})

    user = get_by(:phone_number, phone)
    assert {conn.status, signed_in_as(conn)} == {200, user.id}

    assert {is_nil(user.profile.slug), is_nil(user.phone_confirmed_at), is_nil(user.email),
            is_nil(user.preferences)} == {false, false, true, false}
  end

  # Catches: signing up with a number that has an account making a second one, rather than
  # signing in to it.
  test "signing up with a known number signs in to its account", %{phone: phone} do
    user = phone_user!(phone)

    conn = sign_in(%{phone_number: phone, code: code_for(phone), signup: true})

    assert {conn.status, signed_in_as(conn), Ash.count!(User, authorize?: false)} == {200, user.id, 1}
  end

  # Catches: a wrong code accepted, or a refused sign-up leaving its account behind.
  test "a wrong code is refused, and makes no account", %{phone: phone} do
    code = code_for(phone)
    wrong = if code == "482913", do: "482914", else: "482913"

    conn = sign_in(%{phone_number: phone, code: wrong, signup: true})

    assert {conn.status, error(conn), get_by(:phone_number, phone)} ==
             {400, %{"code" => "verification_invalid_code", "fields" => ["code"]}, nil}
  end

  # Catches: a code that signs in again for whoever reads it later.
  test "a code signs in once", %{phone: phone} do
    phone_user!(phone)
    code = code_for(phone)
    assert sign_in(%{phone_number: phone, code: code}).status == 200

    assert error(sign_in(%{phone_number: phone, code: code}))["code"] ==
             "verification_invalid_code"
  end

  # Catches: codes guessable without limit.
  test "guessing is rate limited per number", %{phone: phone} do
    phone_user!(phone)
    code = code_for(phone)
    wrong = if code == "482913", do: "482914", else: "482913"

    for _ <- 1..10, do: sign_in(%{phone_number: phone, code: wrong})

    conn = sign_in(%{phone_number: phone, code: code})
    assert {conn.status, error(conn)["code"]} == {429, "rate_limited"}
  end

  # Catches: phone sign-in reachable on a deployment that doesn't offer it.
  test "phone sign-in is refused while it's not offered", %{phone: phone} do
    features = Application.get_env(:flirtual, :features)
    Application.put_env(:flirtual, :features, Keyword.put(features, :login, ["email"]))

    conn = sign_in(%{phone_number: phone, code: "482913"})

    assert {conn.status, error(conn)["code"]} == {403, "phone_login_disabled"}
  end
end
