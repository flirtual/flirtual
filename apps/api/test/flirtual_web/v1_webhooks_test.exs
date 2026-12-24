defmodule FlirtualWeb.V1WebhooksTest do
  @moduledoc """
  The paths services outside the app call, kept from before `/v2`: Yoti's notifications, the
  upload worker's variants (a worker deployed before the API still calls them) and the feedback
  bot. Each sender is configured with its URL, so it must keep answering there.
  """
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts, only: [user!: 0, user!: 1]
  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Media.Image
  alias Flirtual.Moderation
  alias Flirtual.Moderation.AgeVerification
  alias Flirtual.Test.Media
  alias Flirtual.Repo

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})
    :ok
  end

  defp bearer(name),
    do: put_req_header(build_conn(), "authorization", "Bearer " <> Application.fetch_env!(:flirtual, name))

  describe "Yoti's notification" do
    setup do
      key = :public_key.generate_key({:rsa, 2048, 65_537})
      {:RSAPrivateKey, _, modulus, exponent, _, _, _, _, _, _, _} = key

      public =
        :public_key.pem_encode([
          :public_key.pem_entry_encode(:SubjectPublicKeyInfo, {:RSAPublicKey, modulus, exponent})
        ])

      yoti = Application.get_env(:flirtual, Flirtual.Yoti, [])
      on_exit(fn -> Application.put_env(:flirtual, Flirtual.Yoti, yoti) end)

      Application.put_env(
        :flirtual,
        Flirtual.Yoti,
        Keyword.merge(yoti,
          sdk_id: "sdk",
          api_key: "key",
          sandbox?: false,
          notification_public_key: public,
          req_options: [plug: {Req.Test, Flirtual.Yoti}]
        )
      )

      %{key: key}
    end

    defp sign(payload, key) do
      payload
      |> :public_key.sign(:sha256, key,
        rsa_padding: :rsa_pkcs1_pss_padding,
        rsa_pss_saltlen: 256 - 32 - 2,
        rsa_mgf1_md: :sha256
      )
      |> Base.encode64()
    end

    defp notify(payload, signature) do
      build_conn()
      |> put_req_header("content-type", "application/json")
      |> post(
        "/v1/age-verification/notification",
        String.replace_suffix(payload, "}", ~s(,"signature":"#{signature}"}))
      )
      |> Map.fetch!(:status)
    end

    # Catches: the notification URL Yoti sessions were opened with no longer reaching the
    # receipt, or reaching it without its signature checked.
    test "is accepted at its old path when Yoti signed it", %{key: key} do
      payload = ~s({"session_key":"unknown","topic":"session_completion"})

      assert {notify(payload, sign(payload, key)), notify(payload, Base.encode64("forged"))} ==
               {200, 400}
    end

    # Catches: a check that errored closed to what Yoti says next, though Yoti lets the user try
    # again in the same session.
    test "lifts the ban when a retry passes after an error", %{key: key} do
      user = user!()
      moderator = user!(tags: [:moderator])

      Oban.Testing.with_testing_mode(:manual, fn ->
        {:ok, _} = Moderation.ban_user(standing(user), "underage", actor: moderator)

        check =
          Ash.Seed.seed!(AgeVerification, %{
            user_id: user.id,
            provider: :yoti,
            status: :pending,
            threshold: 18,
            session_id: "session",
            created_at: DateTime.utc_now() |> DateTime.add(1, :second) |> DateTime.truncate(:second)
          })

        report = fn state, result ->
          Req.Test.stub(Flirtual.Yoti, fn
            %{request_path: "/api/v1/sessions/session/result"} = conn ->
              Req.Test.json(conn, result)

            %{request_path: "/api/v1/report/search"} = conn ->
              Req.Test.json(conn, %{"results" => [%{"error_code" => "E700006"}]})
          end)

          payload = ~s({"session_key":"session","state":"#{state}"})
          200 = notify(payload, sign(payload, key))

          {Ash.reload!(check, authorize?: false) |> Map.take([:status, :error_code]),
           standing(user).moderation_status}
        end

        assert report.("ERROR", %{"status" => "ERROR", "type" => "OVER"}) ==
                 {%{status: :error, error_code: "E700006"}, :banned}

        assert report.("COMPLETE", %{"status" => "COMPLETE", "type" => "OVER", "age" => 18}) ==
                 {%{status: :complete, error_code: nil}, :active}
      end)
    end

    defp standing(user), do: Ash.get!(Moderation.Standing, user.id, authorize?: false)
  end

  # Catches: the variants the upload worker reports at its old path not recorded, or recorded
  # without its token.
  test "the upload worker's variants are recorded at their old path" do
    original_file = Ecto.UUID.generate()
    external_id = Ecto.UUID.generate()

    post_variants = fn conn ->
      Oban.Testing.with_testing_mode(:manual, fn ->
        conn
        |> put_req_header("content-type", "application/json")
        |> post(
          "/v1/images/variants",
          Jason.encode!(%{
            original_file: original_file,
            external_id: external_id,
            blur_id: "blur",
            blur_hash: nil
          })
        )
        |> Map.fetch!(:status)
      end)
    end

    assert {post_variants.(build_conn()), post_variants.(bearer(:image_access_token))} ==
             {401, 201}

    assert [%Image{external_id: ^external_id}] =
             Ash.read!(Image, authorize?: false) |> Enum.filter(&(&1.original_file == original_file))
  end

  # Catches: the feedback bot's old path gone, or open without its token.
  test "the feedback bot reads a profile at its old path" do
    content_origin = Application.get_env(:flirtual, :content_origin)
    on_exit(fn -> Application.put_env(:flirtual, :content_origin, content_origin) end)
    Application.put_env(:flirtual, :content_origin, URI.parse("https://content.test/"))

    user = user!(slug: "elias", status: :visible, profile: %{biography: "<p>Hi</p>"})
    Media.image(profile_id: user.id, external_id: "first", order: 0)

    assert {bearer(:feedback_access_token) |> get("/v1/feedback/elias") |> json_response(200),
            build_conn() |> get("/v1/feedback/elias") |> Map.fetch!(:status)} ==
             {%{
                "bio" => "<p>Hi</p>",
                "image_count" => 1,
                "image_url" => "https://content.test/first/profile"
              }, 401}
  end
end
