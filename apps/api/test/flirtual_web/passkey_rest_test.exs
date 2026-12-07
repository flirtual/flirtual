defmodule FlirtualWeb.PasskeyRestTest do
  @moduledoc """
  Passkeys over HTTP, against a software authenticator: a P-256 key that answers each
  ceremony as a browser would, with `none` attestation.
  """
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts
  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Accounts.{Login, Passkey}
  alias Flirtual.Repo

  @endpoint FlirtualWeb.Endpoint
  @origin "https://localhost:3000"
  @rp_id "localhost"
  # An authenticator model, as a registration names it.
  @aaguid "fbfc3007-154e-4ecc-8c0b-6e020557d7bd"

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    :ok
  end

  defp post_json(conn \\ build_conn(), path, body) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post(path, Jason.encode!(body))
  end

  defp as(user), do: init_test_session(build_conn(), user_token: session!(user).token)

  defp signed_in_as(conn) do
    case conn |> recycle() |> get("/v2/auth/session") do
      %{status: 200} = session -> json_response(session, 200)["user_id"]
      _ -> nil
    end
  end

  defp error_fields(conn),
    do: Enum.flat_map(json_response(conn, conn.status)["errors"], & &1["fields"])

  defp error_code(conn), do: hd(json_response(conn, conn.status)["errors"])["code"]

  defp b64(bytes), do: Base.url_encode64(bytes, padding: false)
  defp unb64(text), do: Base.url_decode64!(text, padding: false)
  defp bytes(value), do: %CBOR.Tag{tag: :bytes, value: value}

  defp authenticator do
    {<<4, x::binary-size(32), y::binary-size(32)>>, private} =
      :crypto.generate_key(:ecdh, :secp256r1)

    %{id: :crypto.strong_rand_bytes(16), private: private, x: x, y: y}
  end

  defp client_data(type, challenge),
    do: Jason.encode!(%{type: type, challenge: challenge, origin: @origin})

  # What `navigator.credentials.create` answers the options with.
  defp attest(key, options) do
    cose_key =
      CBOR.encode(%{1 => 2, 3 => -7, -1 => 1, -2 => bytes(key.x), -3 => bytes(key.y)})

    {:ok, aaguid} = Ecto.UUID.dump(@aaguid)

    auth_data =
      :crypto.hash(:sha256, @rp_id) <>
        <<0x45, 0::32>> <> aaguid <> <<byte_size(key.id)::16>> <> key.id <> cose_key

    attestation =
      CBOR.encode(%{"fmt" => "none", "attStmt" => %{}, "authData" => bytes(auth_data)})

    %{
      attestation_object: b64(attestation),
      client_data_json: b64(client_data("webauthn.create", options["challenge"]))
    }
  end

  # What `navigator.credentials.get` answers the options with.
  defp assert_with(key, options, count \\ 1) do
    auth_data = :crypto.hash(:sha256, @rp_id) <> <<0x05, count::32>>
    client_data_json = client_data("webauthn.get", options["challenge"])
    signed = auth_data <> :crypto.hash(:sha256, client_data_json)

    %{
      raw_id: b64(key.id),
      authenticator_data: b64(auth_data),
      client_data_json: b64(client_data_json),
      signature: b64(:crypto.sign(:ecdsa, :sha256, signed, [key.private, :secp256r1]))
    }
  end

  defp registration_options(user),
    do: json_response(post_json(as(user), "/v2/users/#{user.id}/passkeys/options", %{}), 200)

  defp add(user, key) do
    %{"challenge" => challenge, "options" => options} = registration_options(user)
    post_json(as(user), "/v2/users/#{user.id}/passkeys", Map.put(attest(key, options), :challenge, challenge))
  end

  defp sign_in_options,
    do: json_response(post_json("/v2/auth/passkey/options", %{}), 200)

  describe "adding a passkey" do
    # Catches: a passkey stored without verifying the ceremony, or under someone else, or
    # without the authenticator it came from.
    test "stores the credential the ceremony created, for the signed-in user" do
      user = user!()
      key = authenticator()

      conn = add(user, key)

      assert {conn.status, json_response(conn, 201)["aaguid"]} == {201, @aaguid}

      assert [%{user_id: user_id, credential_id: credential_id}] =
               Ash.read!(Passkey, authorize?: false)

      assert {user_id, credential_id} == {user.id, key.id}
    end

    # Catches: the options leaving out passkeys the user has, so a device makes a second one.
    test "options name the passkeys the user already has" do
      user = user!()
      key = authenticator()
      assert add(user, key).status == 201

      assert %{"options" => %{"excludeCredentials" => [%{"id" => id}]}} =
               registration_options(user)

      assert unb64(id) == key.id
    end

    # Catches: a registration challenge that works for whoever holds it.
    test "a challenge works only for the user it was issued to" do
      [owner, other] = [user!(), user!()]
      %{"challenge" => challenge, "options" => options} = registration_options(owner)
      body = Map.put(attest(authenticator(), options), :challenge, challenge)

      conn = post_json(as(other), "/v2/users/#{other.id}/passkeys", body)

      assert {conn.status, error_fields(conn)} == {400, ["challenge"]}
    end
  end

  # Catches: a passkey added under someone else's path, which would land on the actor anyway.
  test "a passkey is only added under your own path" do
    [user, other] = [user!(), user!()]

    assert {post_json(as(other), "/v2/users/#{user.id}/passkeys/options", %{}).status,
            post_json(as(user), "/v2/users/#{user.id}/passkeys/options", %{}).status} ==
             {403, 200}
  end

  describe "signing in with a passkey" do
    # Catches: a sign-in that doesn't sign in, or leaves no record of the login and the
    # device it came from.
    test "signs in as the passkey's user" do
      user = user!()
      key = authenticator()
      assert add(user, key).status == 201
      %{"challenge" => challenge, "options" => options} = sign_in_options()

      body = key |> assert_with(options) |> Map.merge(%{challenge: challenge, device_id: "phone"})
      conn = post_json("/v2/auth/passkey", body)

      assert {conn.status, signed_in_as(conn)} == {200, user.id}

      assert Repo.get_by!(Login, user_id: user.id) |> Map.take([:method, :device_id]) ==
               %{method: "passkey", device_id: "phone"}
    end

    # Catches: a challenge that can be answered twice, so a captured request replays.
    test "a challenge works once" do
      user = user!()
      key = authenticator()
      assert add(user, key).status == 201
      %{"challenge" => challenge, "options" => options} = sign_in_options()
      assert post_json("/v2/auth/passkey", Map.put(assert_with(key, options), :challenge, challenge)).status == 200

      conn =
        post_json("/v2/auth/passkey", Map.put(assert_with(key, options, 2), :challenge, challenge))

      assert {conn.status, error_fields(conn)} == {400, ["challenge"]}
    end

    # Catches: an assertion trusted without checking its signature against the stored key, or
    # refused without the reason the app shows.
    test "a signature from another key is refused" do
      user = user!()
      key = authenticator()
      assert add(user, key).status == 201
      %{"challenge" => challenge, "options" => options} = sign_in_options()
      forged = %{authenticator() | id: key.id}

      conn =
        post_json("/v2/auth/passkey", Map.put(assert_with(forged, options), :challenge, challenge))

      assert {conn.status, signed_in_as(conn), error_code(conn)} ==
               {400, nil, "passkey_login_failed"}
    end
  end

  describe "removing a passkey" do
    # Catches: anyone able to remove a passkey that isn't theirs.
    test "only its user can remove it" do
      [user, other] = [user!(), user!()]
      id = json_response(add(user, authenticator()), 201)["id"]

      assert {delete(as(other), "/v2/users/#{user.id}/passkeys/#{id}").status,
              delete(as(other), "/v2/users/#{other.id}/passkeys/#{id}").status} == {404, 404}

      assert delete(as(user), "/v2/users/#{user.id}/passkeys/#{id}").status == 204
      assert Ash.read!(Passkey, authorize?: false) == []
    end
  end
end
