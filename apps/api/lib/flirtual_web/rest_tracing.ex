defmodule FlirtualWeb.RestTracing do
  @moduledoc """
  Names a `/v2` request's span for the AshRest route it matched (`GET /v2/users/:user_id`), as
  `OpentelemetryPhoenix` does for Phoenix's own routes. Phoenix only sees the `forward` to
  `FlirtualWeb.RestRouter`, so without this every REST request is `GET /v2`.
  """

  alias OpenTelemetry.SemConv.Incubating.HTTPAttributes
  alias OpenTelemetry.Tracer

  def setup do
    :telemetry.attach(__MODULE__, [:ash_rest, :router, :matched], &__MODULE__.matched/4, nil)
  end

  @doc false
  def matched(_event, _measurements, %{conn: conn, route: route}, _config) do
    Tracer.update_name("#{conn.method} #{route}")
    Tracer.set_attribute(HTTPAttributes.http_route(), route)
  end
end
