defmodule FlirtualWeb.RestTracingTest do
  use ExUnit.Case, async: false

  import Phoenix.ConnTest

  require OpenTelemetry.Tracer, as: Tracer
  require Record

  @endpoint FlirtualWeb.Endpoint

  Record.defrecordp(:span, Record.extract(:span, from_lib: "opentelemetry/include/otel_span.hrl"))

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Flirtual.Repo)
    :otel_batch_processor.set_exporter(:otel_exporter_pid, self())
    on_exit(fn -> :otel_batch_processor.set_exporter(:none, []) end)
  end

  defp server_span_names do
    :otel_tracer_provider.force_flush()

    receive_all()
    |> Enum.filter(&(span(&1, :kind) == :server))
    |> Enum.map(&span(&1, :name))
  end

  defp receive_all(spans \\ []) do
    receive do
      {:span, span} -> receive_all([span | spans])
    after
      100 -> spans
    end
  end

  # Bandit opens the server span in production; ConnTest skips it, so open one the same way.
  defp request(path) do
    Tracer.with_span "GET", %{kind: :server} do
      build_conn() |> get(path)
    end
  end

  test "names a REST request's span for the route it matched" do
    request("/v2/catalog/genders")
    request("/v2/users/#{Ash.UUID.generate()}")

    assert Enum.sort(server_span_names()) == ["GET /v2/catalog/genders", "GET /v2/users/:user_id"]
  end
end
