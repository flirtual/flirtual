defmodule FlirtualWeb.Idempotency do
  @behaviour Plug

  import Plug.Conn

  alias Flirtual.IdempotentRequest

  @impl true
  def init(opts), do: opts

  @impl true
  def call(%Plug.Conn{method: method} = conn, _opts) when method in ~w(GET HEAD OPTIONS),
    do: conn

  def call(conn, _opts) do
    with [key] when byte_size(key) in 16..128 <- get_req_header(conn, "idempotency-key"),
         false <- multipart?(conn) do
      key = scoped_key(conn, key)

      case IdempotentRequest.claim(key, fingerprint(conn)) do
        :claimed ->
          register_before_send(conn, &finish(&1, key))

        {:replay, stored} ->
          replay(conn, stored)

        {:error, :in_progress} ->
          conn
          |> put_resp_header("retry-after", "1")
          |> refuse(409, "request_in_progress", "The first attempt is still running")

        {:error, :completed} ->
          refuse(conn, 409, "request_completed", "The first attempt changed the session")

        {:error, :reused} ->
          refuse(conn, 422, "idempotency_key_reused", "The key was used for another request")
      end
    else
      _ -> conn
    end
  end

  defp refuse(conn, status, code, message) do
    {status, body} =
      AshRest.Error.response(%AshRest.Error{status: status, code: code, message: message})

    conn |> put_status(status) |> Phoenix.Controller.json(body) |> halt()
  end

  defp replay(conn, %{status: status, content_type: content_type, body: body}) do
    conn
    |> then(&if(content_type, do: put_resp_header(&1, "content-type", content_type), else: &1))
    |> put_resp_header("idempotent-replayed", "true")
    |> send_resp(status, body)
    |> halt()
  end

  # Runs before Plug.Session writes the cookie. A response that changes the session can't be
  # replayed, so only its status is kept.
  defp finish(conn, key) do
    response =
      if storable?(conn),
        do: [
          status: conn.status,
          content_type: conn |> get_resp_header("content-type") |> List.first(),
          body: IO.iodata_to_binary(conn.resp_body)
        ],
        else: [status: conn.status]

    IdempotentRequest.store(key, response)
    conn
  end

  defp storable?(%Plug.Conn{state: :set, resp_body: body} = conn) when not is_nil(body),
    do:
      conn.resp_cookies == %{} and
        conn.private[:plug_session_info] not in [:write, :renew, :drop]

  defp storable?(_), do: false

  defp scoped_key(conn, key) do
    scope =
      case conn.assigns do
        %{session: %{id: id}} -> to_string(id)
        %{ended_session_id: id} when is_binary(id) -> id
        _ -> ""
      end

    :crypto.hash(:sha256, [scope, ":", key])
  end

  defp fingerprint(conn) do
    request = {conn.method, conn.request_path, conn.query_string, conn.body_params}
    :crypto.hash(:sha256, :erlang.term_to_binary(request, [:deterministic]))
  end

  defp multipart?(conn) do
    case get_req_header(conn, "content-type") do
      [content_type | _] -> String.starts_with?(content_type, "multipart/")
      _ -> false
    end
  end
end
