defmodule FlirtualWeb.V1WebhooksTest do
  @moduledoc """
  The paths services outside the app call, kept from before `/v2`: Yoti's notifications, the
  upload worker's variants (a worker deployed before the API still calls them) and the feedback
  bot. Each sender is configured with its URL, so it must keep answering there.
  """
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts, only: [user!: 1]
  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Media.Image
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
      Application.put_env(:flirtual, Flirtual.Yoti, Keyword.put(yoti, :notification_public_key, public))

      %{key: key}
    end

    defp notify(signature) do
      body =
        ~s({"session_key":"unknown","topic":"session_completion","signature":"#{signature}"})

      build_conn()
      |> put_req_header("content-type", "application/json")
      |> post("/v1/age-verification/notification", body)
      |> Map.fetch!(:status)
    end

    # Catches: the notification URL Yoti sessions were opened with no longer reaching the
    # receipt, or reaching it without its signature checked.
    test "is accepted at its old path when Yoti signed it", %{key: key} do
      signature =
        ~s({"session_key":"unknown","topic":"session_completion"})
        |> :public_key.sign(:sha256, key,
          rsa_padding: :rsa_pkcs1_pss_padding,
          rsa_pss_saltlen: 256 - 32 - 2,
          rsa_mgf1_md: :sha256
        )
        |> Base.encode64()

      assert {notify(signature), notify(Base.encode64("forged"))} == {200, 400}
    end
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
