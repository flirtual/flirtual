defmodule FlirtualWeb.RetiredApiTest do
  @moduledoc "The first API's routes, retired once the app moved to `/v2`."
  use ExUnit.Case, async: true

  import Phoenix.ConnTest

  @endpoint FlirtualWeb.Endpoint

  # Catches: an old app build getting a 404 (or a page) it reads as "not found", instead of
  # being told the API moved.
  test "a retired route answers 410 Gone" do
    for {method, path} <- [
          {:get, "/v1/users/abc"},
          {:post, "/v1/session"},
          {:delete, "/v1/queue"}
        ] do
      conn = dispatch(build_conn(), @endpoint, method, path)

      assert {method, path, conn.status, json_response(conn, 410)["errors"]} ==
               {method, path, 410,
                [
                  %{
                    "code" => "api_retired",
                    "fields" => [],
                    "message" => "This version of the API is retired; update the app to use /v2"
                  }
                ]}
    end
  end

  # Guard: the routes outside services call stay on /v1.
  test "the health check outside services call still answers" do
    assert build_conn() |> get("/v1/health") |> json_response(200) == %{"status" => "ok"}
  end
end
