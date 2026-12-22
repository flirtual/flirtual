defmodule FlirtualWeb.IdempotencyTest do
  use ExUnit.Case, async: true

  import Plug.Conn
  import Plug.Test

  alias Ecto.Adapters.SQL.Sandbox
  alias Flirtual.{IdempotentRequest, Repo}
  alias FlirtualWeb.Idempotency

  @key "0123456789abcdef0123456789abcdef"

  setup do
    :ok = Sandbox.checkout(Repo)
  end

  defp request(method \\ :post, params \\ %{"bio" => "hello"}, key \\ @key) do
    method
    |> json_conn(params)
    |> then(&if(key, do: put_req_header(&1, "idempotency-key", key), else: &1))
    |> Idempotency.call([])
  end

  defp json_conn(method, params) do
    conn(method, "/v2/profiles/abc/personality", Jason.encode!(params))
    |> put_req_header("content-type", "application/json")
    |> Map.put(:body_params, params)
  end

  defp respond(conn, status, body \\ ~s({"ok":true})) do
    conn |> put_resp_content_type("application/json") |> send_resp(status, body)
  end

  test "a repeated write replays the first response" do
    first = request()
    refute first.halted
    respond(first, 201)

    second = request()
    assert second.halted
    assert second.status == 201
    assert second.resp_body == ~s({"ok":true})
    assert get_resp_header(second, "idempotent-replayed") == ["true"]
    assert [content_type] = get_resp_header(second, "content-type")
    assert content_type =~ "application/json"
  end

  test "a retry while the first is still running is told to wait" do
    refute request().halted

    second = request()
    assert second.halted
    assert second.status == 409
    assert get_resp_header(second, "retry-after") == ["1"]
    assert second.resp_body =~ "request_in_progress"
  end

  test "a first request that never answered is taken over" do
    refute request().halted

    Repo.update_all(IdempotentRequest,
      set: [created_at: DateTime.add(DateTime.utc_now(:second), -200)]
    )

    refute request().halted
  end

  test "a key reused for another request is refused" do
    request() |> respond(200)

    reused = request(:post, %{"bio" => "something else"})
    assert reused.halted
    assert reused.status == 422
    assert reused.resp_body =~ "idempotency_key_reused"
  end

  test "server errors are replayed too, since the write may have half-applied" do
    request() |> respond(500, ~s({"error":"internal_server_error"}))

    assert %{halted: true, status: 500} = request()
  end

  test "a retry of a session change is told it already completed" do
    request() |> put_private(:plug_session_info, :write) |> respond(200)

    retry = request()
    assert retry.halted
    assert retry.status == 409
    assert get_resp_header(retry, "retry-after") == []
    assert retry.resp_body =~ "request_completed"
  end

  test "keys are scoped to the session" do
    request() |> respond(200)

    other =
      json_conn(:post, %{"bio" => "hello"})
      |> put_req_header("idempotency-key", @key)
      |> assign(:session, %{id: "another-session"})
      |> Idempotency.call([])

    refute other.halted
  end

  # Catches: `/v2` left out of the idempotent pipeline, so a retried write runs twice.
  test "a retried /v2 write is replayed rather than run again" do
    user = Flirtual.Test.Profiles.insert_user("idempotent")
    token = Flirtual.Test.Accounts.session!(user).token

    # The cookie a browser holds, since a test session counts as written, which isn't replayed.
    %{"session" => %{value: cookie}} =
      conn(:get, "/v2/session")
      |> init_test_session(user_token: token)
      |> FlirtualWeb.Endpoint.call([])
      |> Map.fetch!(:resp_cookies)

    write = fn ->
      conn(:patch, "/v2/profiles/#{user.id}/personality", ~s({"question1":true}))
      |> put_req_header("content-type", "application/json")
      |> put_req_header("idempotency-key", @key)
      |> put_req_cookie("session", cookie)
      |> FlirtualWeb.Endpoint.call([])
    end

    first = write.()
    second = write.()

    assert {first.status, get_resp_header(first, "idempotent-replayed"), second.status,
            get_resp_header(second, "idempotent-replayed"), second.resp_body == first.resp_body} ==
             {200, [], 200, ["true"], true}
  end

  test "a retried account deletion is told it went through, and only by its own session" do
    user = Flirtual.Test.Profiles.insert_user("deleted-once")

    [cookie, other_cookie] =
      for _ <- 1..2 do
        token = Flirtual.Test.Accounts.session!(user).token

        %{"session" => %{value: cookie}} =
          conn(:get, "/v2/session")
          |> init_test_session(user_token: token)
          |> FlirtualWeb.Endpoint.call([])
          |> Map.fetch!(:resp_cookies)

        cookie
      end

    delete = fn cookie, key ->
      conn =
        conn(:delete, "/v2/users/#{user.id}", ~s({"reason":"bad_matches"}))
        |> put_req_header("content-type", "application/json")
        |> put_req_header("idempotency-key", key)
        |> put_req_cookie("session", cookie)
        |> FlirtualWeb.Endpoint.call([])

      {conn.status, get_resp_header(conn, "idempotent-replayed")}
    end

    assert delete.(cookie, @key) == {204, []}
    assert delete.(cookie, @key) == {204, ["true"]}
    assert {401, []} = delete.(other_cookie, @key)
    assert {401, []} = delete.(cookie, String.reverse(@key))
  end
end
