defmodule FlirtualWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :flirtual

  socket("/live", Phoenix.LiveView.Socket,
    websocket: [connect_info: [session: {FlirtualWeb.Session, :options, []}]]
  )

  socket("/chat", FlirtualWeb.ChatSocket,
    websocket: [check_origin: {FlirtualWeb.ChatSocket, :allowed_origin?, []}],
    longpoll: false
  )

  use Sentry.PlugCapture

  def report_once(%Sentry.Event{source: :plug} = event) do
    Process.put(:crash_reported, true)
    event
  end

  def report_once(%Sentry.Event{source: :logger} = event) do
    if !Process.get(:crash_reported), do: event
  end

  def report_once(event), do: event

  plug FlirtualWeb.ClientIp

  if Code.ensure_loaded?(Tidewave) do
    plug FlirtualWeb.Tidewave
  end

  # Code reloading can be explicitly enabled under the
  # :code_reloader configuration of your endpoint.
  if code_reloading? do
    plug(Phoenix.CodeReloader)
    plug AshPhoenix.Plug.CheckCodegenStatus
    plug(Phoenix.Ecto.CheckRepoStatus, otp_app: :flirtual)
  end

  def get_origins() do
    MapSet.new([
      Application.fetch_env!(:flirtual, :cookie_origin),
      Application.fetch_env!(:flirtual, :origin),
      Application.fetch_env!(:flirtual, :frontend_origin),
      Application.fetch_env!(:flirtual, :frontend_origin)
      |> URI.new!()
      |> Map.put(:scheme, "capacitor")
      |> Map.put(:port, nil)
    ])
    |> MapSet.to_list()
    |> Enum.map(&to_string/1)
    |> Enum.map(&String.downcase/1)
  end

  @cors CORSPlug.init(
          origin: &__MODULE__.get_origins/0,
          headers: [
            "content-type",
            "idempotency-key",
            "retry-count",
            "cache-control",
            "sentry-trace",
            "baggage",
            "authorization",
            "tus-resumable",
            "upload-length",
            "upload-metadata",
            "upload-offset"
          ],
          expose: [
            "retry-after",
            "etag",
            "x-flirtual-machine",
            "x-flirtual-region",
            "x-flirtual-version",
            "location",
            "tus-resumable",
            "upload-offset",
            "upload-length"
          ]
        )

  # CORS runs ahead of the pipeline, not as one of its plugs: Phoenix answers an error raised
  # before the router (`Plug.Parsers` refusing a body, say) from the connection as it entered
  # the endpoint, which would leave the browser hiding the error behind a CORS failure.
  @impl Plug
  def call(conn, opts) do
    case CORSPlug.call(conn, @cors) do
      %Plug.Conn{halted: true} = conn ->
        conn

      conn ->
        try do
          super(conn, opts)
        catch
          kind, reason -> Plug.Conn.WrapperError.reraise(conn, kind, reason, __STACKTRACE__)
        end
    end
  end

  plug(FlirtualWeb.CustomHeaders)

  plug(Phoenix.LiveDashboard.RequestLogger,
    param_key: "request_logger",
    cookie_key: "request_logger"
  )

  plug(Plug.RequestId, http_header: "fly-request-id")
  plug(Plug.Telemetry, event_prefix: [:phoenix, :endpoint])

  plug(Plug.MethodOverride)
  plug(Plug.Head)

  plug(Plug.Parsers,
    parsers: [
      :urlencoded,
      {:multipart,
       length: 1_000_000,
       file_length: 20_000_000,
       multipart_to_params: {AshRest.Multipart, :to_params, []}},
      # A moderator's image search sends a picture of up to 10 MB as base64.
      {:json, length: 15_000_000}
    ],
    pass: ["*/*"],
    body_reader:
      {AshHooks.BodyReader, :read_body,
       [only: ["/v1/age-verification/notification", "/v1/chargebee", "/v1/revenuecat"]]},
    json_decoder: Phoenix.json_library()
  )

  plug(Sentry.PlugContext,
    request_id_header: "fly-request-id"
  )

  plug(FlirtualWeb.Session)

  plug(FlirtualWeb.Router)
end
