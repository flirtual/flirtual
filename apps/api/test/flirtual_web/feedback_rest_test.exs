defmodule FlirtualWeb.FeedbackRestTest do
  @moduledoc "The feedback bot reading a user by slug, with its access token as a bearer token."
  use ExUnit.Case, async: false

  import Flirtual.Test.Accounts, only: [session!: 1, user!: 1]
  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Repo
  alias Flirtual.User.Profile.Image

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Sandbox.checkout(Repo)
    Sandbox.mode(Repo, {:shared, self()})

    content_origin = Application.get_env(:flirtual, :content_origin)
    on_exit(fn -> Application.put_env(:flirtual, :content_origin, content_origin) end)
    Application.put_env(:flirtual, :content_origin, URI.parse("https://content.test/"))
    :ok
  end

  defp feedback(conn, slug), do: get(conn, "/api/rest/users/by-slug/#{slug}/feedback")

  defp bot do
    token = Application.fetch_env!(:flirtual, :feedback_access_token)
    put_req_header(build_conn(), "authorization", "Bearer " <> token)
  end

  defp image!(user, external_id, order) do
    Repo.insert!(%Image{
      profile_id: user.id,
      original_file: Ecto.UUID.generate(),
      external_id: external_id,
      order: order
    })
  end

  # Catches: the first image picked by insertion rather than order, or the bio and count
  # read from the wrong place.
  test "the bot reads a visible user's bio and first image" do
    user = user!(slug: "elias", status: :visible)
    Repo.update_all(Flirtual.User.Profile, set: [biography: "<p>Hi</p>"])
    image!(user, "second", 1)
    image!(user, "first", 0)

    assert bot() |> feedback("elias") |> json_response(200) == %{
             "bio" => "<p>Hi</p>",
             "image_count" => 2,
             "image_url" => "https://content.test/first/profile"
           }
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
