defmodule FlirtualWeb.CorsTest do
  use ExUnit.Case, async: true

  import Phoenix.ConnTest
  import Plug.Conn

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Flirtual.Repo)
  end

  defp origin, do: :flirtual |> Application.fetch_env!(:frontend_origin) |> URI.to_string()

  defp from_app(conn), do: put_req_header(conn, "origin", origin())

  defp allowed(headers), do: List.keyfind(headers, "access-control-allow-origin", 0)

  # Catches an error raised before the router (here `Plug.Parsers` refusing a malformed body)
  # being answered without CORS headers, which the browser reports as a CORS failure rather
  # than handing the app the error.
  test "an error raised before the router still answers with CORS headers" do
    {status, headers, _body} =
      assert_error_sent(400, fn ->
        build_conn()
        |> from_app()
        |> put_req_header("content-type", "application/json")
        |> post("/v2/session", "{not json")
      end)

    assert {status, allowed(headers)} == {400, {"access-control-allow-origin", origin()}}
  end

  # Catches a preflight left to the router, which has no OPTIONS routes, and an answer that
  # loses its CORS headers.
  test "a preflight is answered on its own, and an answer carries CORS headers" do
    preflight =
      build_conn()
      |> from_app()
      |> put_req_header("access-control-request-method", "PATCH")
      |> options("/v2/session")

    answer = build_conn() |> from_app() |> get("/v2/config")

    assert {preflight.status, allowed(preflight.resp_headers), answer.status,
            allowed(answer.resp_headers)} ==
             {204, {"access-control-allow-origin", origin()}, 200,
              {"access-control-allow-origin", origin()}}
  end
end
