defmodule FlirtualWeb.RetiredApi do
  @moduledoc """
  Answers whatever is left of the first API, under `/v1`, with 410 Gone: it moved to `/v2`. The
  `/v1` routes outside services call (webhooks, OAuth callbacks, email links, uploads) stay, and
  `FlirtualWeb.LegacyController` serves the ones that moved.
  """
  @behaviour Plug

  @impl true
  def init(options), do: options

  @impl true
  def call(conn, _options) do
    {status, body} =
      AshRest.Error.response(%AshRest.Error{
        status: 410,
        code: "api_retired",
        message: "This version of the API is retired; update the app to use /v2"
      })

    conn
    |> Plug.Conn.put_status(status)
    |> Phoenix.Controller.json(body)
    |> Plug.Conn.halt()
  end
end
