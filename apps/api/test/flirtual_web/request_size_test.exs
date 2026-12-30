defmodule FlirtualWeb.RequestSizeTest do
  @moduledoc "How much a request may carry, through the endpoint as it is configured."
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox

  @endpoint FlirtualWeb.Endpoint

  setup do: Sandbox.checkout(Flirtual.Repo)

  # Catches: a picture a moderator searches with refused for its size before the search sees it.
  # Signed out, an accepted body gets as far as being told to sign in.
  test "a picture of 10 MB can be searched with" do
    data = 10_000_000 |> :crypto.strong_rand_bytes() |> Base.encode64()

    conn =
      build_conn()
      |> put_req_header("content-type", "application/json")
      |> post("/v2/moderation/images/search", Jason.encode!(%{data: data}))

    assert conn.status in [401, 403]
  end
end
