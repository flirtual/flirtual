defmodule FlirtualWeb.FeedbackRestTest do
  @moduledoc "The feedback bot reading a user by slug or id, with its access token as a bearer token."
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts, only: [session!: 1, user!: 1]
  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Repo

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})

    content_origin = Application.get_env(:flirtual, :content_origin)
    on_exit(fn -> Application.put_env(:flirtual, :content_origin, content_origin) end)
    Application.put_env(:flirtual, :content_origin, URI.parse("https://content.test/"))
    :ok
  end

  defp feedback(conn, reference), do: get(conn, "/v2/profiles/#{reference}/feedback")

  defp bot do
    token = Application.fetch_env!(:flirtual, :feedback_access_token)
    put_req_header(build_conn(), "authorization", "Bearer " <> token)
  end

  defp image!(user, external_id, order),
    do: Flirtual.Test.Media.image(profile_id: user.id, external_id: external_id, order: order)

  # Catches: the first image picked by insertion rather than order, the bio and count read
  # from the wrong place, or a profile named by its id rather than its slug not found.
  test "the bot reads a visible user's bio and first image, by slug or id" do
    user = user!(slug: "elias", status: :visible, profile: %{biography: "<p>Hi</p>"})
    image!(user, "second", 1)
    image!(user, "first", 0)

    expected = %{
      "bio" => "<p>Hi</p>",
      "image_count" => 2,
      "image_url" => "https://content.test/first/profile"
    }

    assert {bot() |> feedback("elias") |> json_response(200),
            bot() |> feedback(user.id) |> json_response(200)} == {expected, expected}
  end

  # Catches: a user who isn't visible shown to the bot, or the route open to anyone without
  # its token, signed in or not.
  test "only the bot reads, and only visible users" do
    user!(slug: "hidden", status: :onboarded)
    visible = user!(slug: "shown", status: :visible)

    signed_in = init_test_session(build_conn(), user_token: session!(visible).token)

    assert {bot() |> feedback("hidden") |> Map.fetch!(:status),
            build_conn() |> put_req_header("authorization", "Bearer wrong") |> feedback("shown") |> Map.fetch!(:status),
            signed_in |> feedback("shown") |> Map.fetch!(:status),
            build_conn() |> feedback("shown") |> Map.fetch!(:status)} == {404, 401, 403, 401}
  end
end
