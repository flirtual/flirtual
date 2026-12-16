defmodule FlirtualWeb.SupportRestTest do
  @moduledoc "Support tickets and articles over HTTP, as the support widget sends them."
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Plug.Conn

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.Repo

  @endpoint FlirtualWeb.Endpoint

  setup do
    :ok = Sandbox.checkout(Repo)
    freshdesk = Application.get_env(:flirtual, Flirtual.Freshdesk, [])
    Application.put_env(:flirtual, Flirtual.Freshdesk, domain: "test", api_key: "test")
    on_exit(fn -> Application.put_env(:flirtual, Flirtual.Freshdesk, freshdesk) end)
    :ok
  end

  # Without a captcha, every ticket stops before Freshdesk.
  @ticket %{name: "Ada", email: "ada@example.com", subject: "Help", description: "Please"}

  defp file_ticket(ip) do
    build_conn()
    |> put_req_header("cf-connecting-ip", ip)
    |> put_req_header("content-type", "application/json")
    |> post("/v2/support/tickets", Jason.encode!(@ticket))
  end

  # Public, so `FlirtualWeb.ClientIp` takes it from the header rather than skipping it as a proxy.
  defp unique_ip,
    do: "198.18.#{rem(System.unique_integer([:positive]), 250)}.#{:rand.uniform(250)}"

  # Catches: a visitor's ticket filed without passing Turnstile.
  test "a visitor's ticket needs a captcha" do
    assert %{"errors" => [%{"code" => "turnstile_required", "fields" => ["captcha"]}]} =
             unique_ip() |> file_ticket() |> json_response(400)
  end

  # Catches: the per-address limit missing, or keyed on something other than the address.
  test "an address files ten tickets an hour" do
    ip = unique_ip()
    statuses = for _ <- 1..11, do: file_ticket(ip).status
    assert statuses == List.duplicate(400, 10) ++ [429]
  end

  # Catches: the per-user limit applied to visitors, who would all share one bucket.
  test "visitors from different addresses don't share a limit" do
    statuses = for _ <- 1..11, do: file_ticket(unique_ip()).status
    assert statuses == List.duplicate(400, 11)
  end

  # Catches: support offered on a brand without Freshdesk.
  test "support is not found without Freshdesk" do
    Application.put_env(:flirtual, Flirtual.Freshdesk, [])

    assert unique_ip() |> file_ticket() |> Map.fetch!(:status) == 404
    assert build_conn() |> get("/v2/support/articles") |> Map.fetch!(:status) == 404
  end
end
