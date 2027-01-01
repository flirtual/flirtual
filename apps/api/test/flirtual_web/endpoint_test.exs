defmodule FlirtualWeb.EndpointTest do
  use ExUnit.Case, async: true

  alias FlirtualWeb.Endpoint

  test "a crash is reported to Sentry once" do
    logged = struct(Sentry.Event, source: :logger)
    assert Endpoint.report_once(logged) == logged

    crash = struct(Sentry.Event, source: :plug)
    assert Endpoint.report_once(crash) == crash
    assert Endpoint.report_once(logged) == nil
  end
end
