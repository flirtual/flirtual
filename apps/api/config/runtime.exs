import Config

defmodule Env do
  import Config

  def get(name, opts \\ []) do
    case System.get_env(name) do
      value when value in [nil, ""] -> opts[:default]
      value -> value
    end
  end

  # Required in production (or with always?: true); falls back to opts[:default] otherwise.
  def get!(name, opts \\ []) do
    case get(name) do
      nil ->
        if config_env() == :prod or opts[:always?] == true,
          do: raise("missing environment variable: #{name}"),
          else: opts[:default]

      value ->
        value
    end
  end

  def bool(name, opts \\ []) do
    case get(name) do
      value when value in ~w(true 1) -> true
      value when value in ~w(false 0) -> false
      _ -> opts[:default]
    end
  end
end

prod? = config_env() == :prod
dev? = not prod?
canary? = Env.bool("CANARY", default: false)

environment_name =
  cond do
    prod? and canary? -> :canary
    prod? -> :production
    dev? -> :development
    true -> config_env()
  end

version = Env.get("VERSION", default: Env.get("GIT_COMMIT_SHA"))

if Env.get("PHX_SERVER") && Env.get("RELEASE_NAME") do
  config :flirtual, FlirtualWeb.Endpoint, server: true
end

config :flirtual,
       :custom_headers,
       [
         {"x-flirtual-machine", Env.get("FLY_MACHINE_ID")},
         {"x-flirtual-region", Env.get("FLY_REGION")},
         {"x-flirtual-version", version}
       ]
       |> Enum.reject(fn {_name, value} -> value in [nil, ""] end)

config :flirtual,
  canary?: canary?,
  expose_error_details?: dev? or canary?,
  session_signing_salt: Env.get!("SESSION_SIGNING_SALT", default: "local_M0aOkiQYko"),
  # Shared dev tokens: must match apps/image-classification/.env.local and flirtualbot.
  image_access_token:
    Env.get!("IMAGE_ACCESS_TOKEN",
      default: "local_lk8agDaGutgEWwTBssV2f1Y0bOctRAHa89AZgmjFUh462F0N32tPwTjtynG"
    ),
  feedback_access_token:
    Env.get!("FEEDBACK_ACCESS_TOKEN",
      default: "local_u3HxXMz7yp0KxkewdJkUQQSCjZJZLehA6TFdgpQaKj8Zxmo4OxIygcUWvhy"
    ),
  stereo2spatial_access_token: Env.get("STEREO2SPATIAL_ACCESS_TOKEN"),
  stereo2spatial_origin:
    Env.get("STEREO2SPATIAL_ORIGIN", default: "https://stereo2spatial.kfarwell.org")

# Until portless passes apps each other's URLs: https://github.com/vercel-labs/portless/issues/408
{default_origin, default_frontend_origin} =
  case Env.get("PORTLESS_URL") do
    nil ->
      {"https://localhost:4001", "https://localhost:3000"}

    portless_url ->
      case URI.parse(portless_url) do
        %URI{host: "api." <> frontend_host} = portless_origin ->
          {portless_url, URI.to_string(%{portless_origin | host: frontend_host})}

        _ ->
          raise "PORTLESS_URL must be the frontend's hostname with an api. label, got #{portless_url}"
      end
  end

origin = URI.parse(Env.get!("ORIGIN", default: default_origin))
frontend_origin = Env.get!("FRONTEND_ORIGIN", default: default_frontend_origin)
content_origin = Env.get("BUCKET_CONTENT_ORIGIN")
uploads_origin = Env.get("BUCKET_UPLOADS_ORIGIN")
retained_origin = Env.get("BUCKET_RETAINED_ORIGIN")
image_classification_origin = Env.get("IMAGE_CLASSIFICATION_ORIGIN")

config :flirtual,
  origin: origin,
  app_scheme: Env.get("APP_SCHEME", default: "flirtual"),
  frontend_origin: URI.parse(frontend_origin),
  cookie_origin: URI.parse(Env.get("ROOT_ORIGIN", default: frontend_origin)),
  content_origin: content_origin && URI.parse(content_origin),
  uploads_origin: uploads_origin && URI.parse(uploads_origin),
  retained_origin: retained_origin && URI.parse(retained_origin),
  image_classification_origin: image_classification_origin

config :flirtual, :buckets, %{
  content: Env.get!("BUCKET_CONTENT"),
  content_uploads: Env.get!("BUCKET_CONTENT_UPLOADS"),
  content_retained: Env.get!("BUCKET_CONTENT_RETAINED"),
  content_quarantine: Env.get!("BUCKET_CONTENT_QUARANTINE"),
  stats: Env.get!("BUCKET_STATS")
}

feature_list = fn name, default ->
  (System.get_env(name) || default)
  |> String.split(",")
  |> Enum.map(&String.trim/1)
  |> Enum.reject(&(&1 == ""))
end

feature_connections = feature_list.("FEATURE_CONNECTIONS", "discord,vrchat,google,apple,meta")

config :flirtual, :features,
  homie_mode?: Env.bool("FEATURE_HOMIE_MODE", default: true),
  personality?: Env.bool("FEATURE_PERSONALITY", default: true),
  vr_tags?: Env.bool("FEATURE_VR_TAGS", default: true),
  vrchat?: Env.bool("FEATURE_VRCHAT", default: true),
  playlists?: Env.bool("FEATURE_PLAYLISTS", default: true),
  timezones?: Env.bool("FEATURE_TIMEZONES", default: true),
  custom_interests?: Env.bool("FEATURE_CUSTOM_INTERESTS", default: true),
  advanced_filters?: Env.bool("FEATURE_ADVANCED_FILTERS", default: true),
  login: feature_list.("FEATURE_LOGIN", "email,discord,google,apple"),
  connections: feature_connections

brand_colors = fn name, default ->
  case Env.get(name) do
    nil ->
      default

    value ->
      case value |> String.split(",") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == "")) do
        [start, stop] -> {start, stop}
        _ -> default
      end
  end
end

config :flirtual, :brand,
  name: Env.get("BRAND_NAME", default: "Flirtual"),
  legal_name: Env.get("BRAND_LEGAL_NAME"),
  legal_address: Env.get("BRAND_LEGAL_ADDRESS"),
  date_colors: brand_colors.("BRAND_DATE_COLORS", {"#ff8975", "#e9658b"}),
  date_dark_colors: brand_colors.("BRAND_DATE_DARK_COLORS", {"#b24592", "#e9658b"}),
  background_color: Env.get("BRAND_BACKGROUND_COLOR", default: "#fffaf0"),
  support_origin: Env.get("BRAND_SUPPORT_ORIGIN"),
  socials: %{
    discord: Env.get("BRAND_SOCIAL_DISCORD"),
    x: Env.get("BRAND_SOCIAL_X"),
    bluesky: Env.get("BRAND_SOCIAL_BLUESKY"),
    instagram: Env.get("BRAND_SOCIAL_INSTAGRAM")
  }

config :flirtual, Flirtual.Mailer,
  domains: %{
    "transactional" =>
      Env.get("MAIL_DOMAIN_TRANSACTIONAL", default: URI.parse(frontend_origin).host),
    "marketing" => Env.get("MAIL_DOMAIN_MARKETING", default: URI.parse(frontend_origin).host)
  },
  reply_domain: Env.get("MAIL_REPLY_DOMAIN", default: URI.parse(frontend_origin).host),
  configuration_sets: %{
    "transactional" => Env.get("SES_CONFIGURATION_SET_TRANSACTIONAL", default: "account"),
    "marketing" => Env.get("SES_CONFIGURATION_SET_MARKETING", default: "notify")
  }

secret_key_base =
  Env.get!(
    "SECRET_KEY_BASE",
    default:
      "local_1TGGlvHyCZNDDLHq2HEwlFhrNZ519f0XT8MHIqAE4UcbdMEuHz0zr5zo0thFfbsTrFmkZ5G955hEau2jAA"
  )

config :flirtual, FlirtualWeb.Endpoint,
  secret_key_base: secret_key_base,
  live_view: [signing_salt: Env.get!("LIVE_VIEW_SIGNING_SALT", default: "local_gwbAO9QRWu")],
  url: [host: origin.host, port: origin.port]

encryption_keys = [
  "ENCRYPTION_KEY"
  |> Env.get!(default: "local_cqaKQPUzwgkOM7sQrcRn2upTMnTV4vImZPg702")
  |> String.trim()
  | "PREVIOUS_ENCRYPTION_KEYS"
    |> Env.get(default: "")
    |> String.split(",")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
]

if Enum.any?(encryption_keys, &(byte_size(&1) < 32)),
  do: raise("encryption keys must be at least 32 characters")

config :flirtual, Flirtual.Encrypted, keys: encryption_keys

config :flirtual, FlirtualWeb.Session,
  same_site: if(dev?, do: "None", else: "Lax"),
  secure: origin.scheme == "https"

local_uploads? = is_nil(Env.get("R2_HOSTNAME"))

local_uploads_dir =
  if local_uploads? do
    Env.get("LOCAL_UPLOADS_DIR",
      default: :code.priv_dir(:flirtual) |> to_string() |> Path.join("uploads")
    )
  end

config :flirtual,
  local_uploads?: local_uploads?,
  local_uploads_dir: local_uploads_dir,
  upload_url: Env.get("UPLOAD_URL", default: frontend_origin <> "/upload/attachments"),
  upload_secret: Env.get("UPLOAD_SECRET") || Base.encode64(secret_key_base)

unless local_uploads? do
  config :ex_aws,
    access_key_id: Env.get!("R2_ACCESS_KEY_ID", always?: true),
    secret_access_key: Env.get!("R2_SECRET_ACCESS_KEY", always?: true),
    s3: [host: Env.get!("R2_HOSTNAME"), region: "auto"],
    http_client: ExAws.Request.Req

  config :ex_aws, :req_opts, finch: [name: Flirtual.Finch], receive_timeout: 30_000
end

discord_client_id = Env.get("DISCORD_CLIENT_ID")

if discord_client_id do
  config :flirtual, Flirtual.Discord,
    client_id: discord_client_id,
    client_secret: Env.get!("DISCORD_CLIENT_SECRET", always?: true),
    access_token: Env.get("DISCORD_ACCESS_TOKEN")
end

config :flirtual, Flirtual.Discord,
  webhook_moderation_reports: Env.get("DISCORD_WEBHOOK_MODERATION_REPORTS"),
  webhook_moderation_flags: Env.get("DISCORD_WEBHOOK_MODERATION_FLAGS"),
  webhook_moderation_duplicates: Env.get("DISCORD_WEBHOOK_MODERATION_DUPLICATES"),
  webhook_moderation_pics: Env.get("DISCORD_WEBHOOK_MODERATION_PICS"),
  webhook_moderation_actions: Env.get("DISCORD_WEBHOOK_MODERATION_ACTIONS"),
  webhook_moderation_acknowledgements: Env.get("DISCORD_WEBHOOK_MODERATION_ACKNOWLEDGEMENTS"),
  webhook_admin: Env.get("DISCORD_WEBHOOK_ADMIN")

# Each integration below is off until its first variable is set; the rest are then required.
apple_key = Env.get("APPLE_KEY")

if apple_key do
  # APNS shares the key; the sign-in ids are only needed for Apple sign-in.
  apple_signin = fn name ->
    if "apple" in feature_connections, do: Env.get!(name, always?: true), else: Env.get(name)
  end

  config :flirtual, Flirtual.Apple,
    key: apple_key,
    key_id: Env.get!("APPLE_KEY_ID", always?: true),
    team_id: Env.get!("APPLE_TEAM_ID", always?: true),
    app_id: apple_signin.("APPLE_SIGNIN_APP_ID"),
    service_id: apple_signin.("APPLE_SIGNIN_SERVICE_ID")

  config :flirtual, Flirtual.APNS,
    adapter: Pigeon.APNS,
    key: apple_key,
    key_identifier: Env.get!("APPLE_KEY_ID", always?: true),
    team_id: Env.get!("APPLE_TEAM_ID", always?: true),
    topic: Env.get!("APNS_TOPIC", always?: true),
    mode: if(prod?, do: :prod, else: :dev)
end

config :flirtual, Flirtual.Google,
  web_client_id: Env.get("GOOGLE_CLIENT_ID"),
  web_client_secret: Env.get("GOOGLE_CLIENT_SECRET"),
  ios_client_id: Env.get("GOOGLE_IOS_CLIENT_ID")

config :flirtual, Flirtual.Notify,
  configuration_id: Env.get("NOTIFY_CONFIGURATION_ID"),
  region: Env.get("NOTIFY_REGION", default: "us-east-1"),
  access_key: Env.get("NOTIFY_ACCESS_KEY"),
  secret: Env.get("NOTIFY_SECRET")

config :flirtual, Flirtual.Meta,
  app_id: Env.get("META_APP_ID"),
  app_secret: Env.get("META_APP_SECRET"),
  organization_id: Env.get("META_ORGANIZATION_ID")

vrchat_username = Env.get("VRCHAT_USERNAME")

if vrchat_username do
  config :flirtual, Flirtual.VRChat,
    username: vrchat_username,
    password: Env.get!("VRCHAT_PASSWORD", always?: true),
    totp_secret: Env.get!("VRCHAT_TOTP_SECRET", always?: true)
end

# We pin rp_id to flirtu.al to keep passkeys valid that were created before
# moving to flirtual.com.
config :wax_,
  origin: frontend_origin,
  rp_id: Env.get("WEBAUTHN_RP_ID", default: URI.parse(frontend_origin).host)

config :joken,
  default_signer: Env.get!("JOKEN_SECRET", default: "local_Ru3m3hN7uAxO2snCb030SDyzDyR")

fcm_project_id = Env.get("FCM_PROJECT_ID")

if fcm_project_id do
  config :flirtual, Flirtual.FCM,
    adapter: Pigeon.FCM,
    project_id: fcm_project_id,
    auth: Flirtual.Goth
end

chat_allowed_hosts = Env.get("CHAT_ALLOWED_HOSTS")

if chat_allowed_hosts do
  config :flirtual, Flirtual.Chat.Links, hosts: String.split(chat_allowed_hosts, ",", trim: true)
end

chat_allowed_matches = Env.get("CHAT_ALLOWED_MATCHES")

if chat_allowed_matches do
  config :flirtual, Flirtual.Chat.Links, matches: JSON.decode!(chat_allowed_matches)
end

talkjs_app_id = Env.get("TALKJS_APP_ID")

if talkjs_app_id do
  config :flirtual, Flirtual.Talkjs,
    app_id: talkjs_app_id,
    access_token: Env.get!("TALKJS_ACCESS_TOKEN", always?: true)
end

config :flirtual, Flirtual.Turnstile,
  app_id: Env.get!("TURNSTILE_APP_ID"),
  # Cloudflare's "always passes" testing secret keeps registration usable in dev.
  # https://developers.cloudflare.com/turnstile/troubleshooting/testing/#test-secret-keys
  access_token: Env.get!("TURNSTILE_ACCESS_TOKEN", default: "1x0000000000000000000000000000000AA")

freshdesk_domain = Env.get("FRESHDESK_DOMAIN")

if freshdesk_domain do
  config :flirtual, Flirtual.Freshdesk,
    domain: freshdesk_domain,
    api_key: Env.get!("FRESHDESK_API_KEY", always?: true),
    moderation_group_id:
      Env.get("FRESHDESK_MODERATION_GROUP_ID") |> then(&(&1 && String.to_integer(&1))),
    # The `cf_` names Freshdesk generated for the appeal ticket fields.
    appeal_fields: %{
      profile: Env.get!("FRESHDESK_PROFILE_FIELD"),
      date: Env.get!("FRESHDESK_BAN_DATE_FIELD"),
      moderator: Env.get!("FRESHDESK_MODERATOR_FIELD"),
      reason: Env.get!("FRESHDESK_BAN_REASON_FIELD"),
      details: Env.get!("FRESHDESK_BAN_DETAILS_FIELD")
    }
end

config :flirtual, Flirtual.Yoti,
  sdk_id: Env.get("YOTI_SDK_ID"),
  private_key: Env.get("YOTI_PRIVATE_KEY"),
  api_key: Env.get("YOTI_API_KEY"),
  notification_public_key: Env.get("YOTI_NOTIFICATION_PUBLIC_KEY"),
  sandbox?: Env.bool("YOTI_SANDBOX", default: dev?)

listmonk_url = Env.get("LISTMONK_URL")

if listmonk_url do
  config :flirtual, Flirtual.Listmonk,
    url: listmonk_url,
    username: Env.get!("LISTMONK_USERNAME", always?: true),
    password: Env.get!("LISTMONK_PASSWORD", always?: true),
    newsletter_list_id:
      Env.get!("LISTMONK_NEWSLETTER_LIST_ID", always?: true) |> String.to_integer(),
    everyone_list_id: Env.get!("LISTMONK_EVERYONE_LIST_ID", always?: true) |> String.to_integer()
end

chargebee_namespace = Env.get("CHARGEBEE_NAMESPACE")

if chargebee_namespace do
  config :chargebeex,
    namespace: chargebee_namespace,
    api_key: Env.get!("CHARGEBEE_ACCESS_TOKEN", always?: true),
    http_client: Flirtual.Chargebee.ReqClient

  config :flirtual, FlirtualWeb.ChargebeeController,
    signing_secret: Env.get!("CHARGEBEE_SIGNING_SECRET", always?: true)
end

revenuecat_access_token = Env.get("REVENUECAT_ACCESS_TOKEN")

if revenuecat_access_token do
  config :flirtual, FlirtualWeb.RevenueCatController,
    api_key: revenuecat_access_token,
    apple_key: Env.get!("REVENUECAT_APPLE_KEY", always?: true),
    google_key: Env.get!("REVENUECAT_GOOGLE_KEY", always?: true),
    signing_secret: Env.get!("REVENUECAT_SIGNING_SECRET", always?: true),
    project_id: Env.get!("REVENUECAT_PROJECT_ID", always?: true)
end

config :flirtual, Flirtual.LLM, model: Env.get("LLM_MODEL", default: "anthropic:claude-sonnet-5")

config :req_llm, anthropic_api_key: Env.get("ANTHROPIC_ACCESS_TOKEN")

config :flirtual, Flirtual.ObanWorkers,
  enabled_workers:
    if(prod?,
      do:
        [:compute_queue, :search_index, :search_state] ++
          if(chargebee_namespace, do: [:chargebee], else: []) ++
          if(listmonk_url, do: [:listmonk], else: []) ++
          if(talkjs_app_id, do: [:talkjs], else: []),
      else: [:compute_queue, :search_index, :search_state]
    ),
  enabled_cron_tasks:
    if(prod?,
      do: [
        :like_digest,
        :prune_sessions,
        :prune_banned,
        :prune_inactive,
        :reconcile_entitlements,
        :refresh_connections
      ],
      else: [
        :like_digest,
        :prune_sessions
      ]
    ),
  email_rate_limit: Env.get("EMAIL_RATE_LIMIT", default: "1") |> String.to_integer()

config :flirtual, Oban,
  queues: [
    default: Env.get("OBAN_DEFAULT_CONCURRENCY", default: "6") |> String.to_integer(),
    matchmaking: Env.get("OBAN_MATCHMAKING_CONCURRENCY", default: "4") |> String.to_integer(),
    notifications: Env.get("OBAN_NOTIFICATIONS_CONCURRENCY", default: "3") |> String.to_integer(),
    connections: Env.get("OBAN_CONNECTIONS_CONCURRENCY", default: "1") |> String.to_integer(),
    image_classification:
      Env.get("OBAN_IMAGE_CLASSIFICATION_CONCURRENCY", default: "1") |> String.to_integer(),
    image_spatial: Env.get("OBAN_IMAGE_SPATIAL_CONCURRENCY", default: "1") |> String.to_integer()
  ]

# Manticore over MySQL protocol.
config :flirtual, Flirtual.Search.Repo,
  hostname: Env.get!("MANTICORE_HOST", default: "localhost"),
  port: Env.get("MANTICORE_PORT", default: "9306") |> String.to_integer(),
  username: "api",
  password: Env.get("MANTICORE_PASSWORD"),
  database: nil,
  pool_size: Env.get("MANTICORE_POOL_SIZE", default: "10") |> String.to_integer(),
  queue_target: 5000,
  socket_options: if(Env.get("MANTICORE_IPV6"), do: [:inet6], else: [])

config :flirtual, Flirtual.Tunnel, token: Env.get("TUNNEL_TOKEN")

config :flirtual, FlirtualWeb.ClientIp,
  header:
    (case Env.get("CLIENT_IP_HEADER", default: "cf-connecting-ip") do
       "none" -> nil
       header -> String.downcase(header)
     end),
  proxies:
    "CLIENT_IP_PROXIES"
    |> Env.get(default: "127.0.0.0/8,::1,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,fc00::/7")
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)

if prod? do
  app_name =
    Env.get("FLY_APP_NAME") ||
      raise "FLY_APP_NAME not available"

  config :libcluster,
    topologies: [
      fly6pn: [
        strategy: Cluster.Strategy.DNSPoll,
        config: [
          polling_interval: 5_000,
          query: "#{app_name}.internal",
          node_basename: app_name
        ]
      ]
    ]

  config :flirtual, Flirtual.Repo,
    url: Env.get!("DATABASE_URL"),
    pool_size: String.to_integer(Env.get("POOL_SIZE", default: "10")),
    queue_target: String.to_integer(Env.get("QUEUE_TARGET", default: "50")),
    queue_interval: String.to_integer(Env.get("QUEUE_INTERVAL", default: "1000")),
    socket_options: if(Env.get("ECTO_IPV6"), do: [:inet6], else: [])

  # Give Oban its own connection pool (started in application.ex when
  # :oban_pool_size is set) so its query volume doesn't contend with the pool
  # serving web requests. https://hexdocs.pm/oban/scaling.html#pooling
  config :flirtual, :oban_pool_size, String.to_integer(Env.get("OBAN_POOL_SIZE", default: "10"))

  config :flirtual, Oban, get_dynamic_repo: {Flirtual.Repo, :oban_repo, []}

  ses_region = Env.get("SES_REGION")

  # Without SES, mail is logged whole, so a new stack's confirmation links can still be read.
  config :flirtual,
         Flirtual.Mailer,
         if(ses_region,
           do: [
             adapter: Swoosh.Adapters.AmazonSES,
             region: ses_region,
             access_key: Env.get!("SES_ACCESS_KEY"),
             secret: Env.get!("SES_SECRET")
           ],
           else: [adapter: Swoosh.Adapters.Logger, log_full_email: true]
         )

  config :swoosh, :api_client, Swoosh.ApiClient.Finch
end

telemetry? = Env.bool("TELEMETRY", default: true)

config :flirtual, telemetry?: telemetry?

config :opentelemetry, traces_exporter: :none

config :sentry, dsn: nil

sentry_dsn = telemetry? && Env.get("SENTRY_DSN")

if sentry_dsn do
  {traces_sample_rate, _} = Float.parse(Env.get("SENTRY_TRACES", default: "0.1"))
  enable_logs? = Env.bool("SENTRY_LOGS", default: true)

  config :sentry,
    dsn: sentry_dsn,
    environment_name: environment_name,
    release: version,
    traces_sample_rate: traces_sample_rate,
    logs: [level: if(enable_logs?, do: :info)],
    integrations: [
      oban: [
        capture_errors: true,
        cron: [enabled: true]
      ]
    ]

  config :opentelemetry,
    span_processor: {Sentry.OpenTelemetry.SpanProcessor, []},
    sampler: {Flirtual.OpenTelemetry.Sampler, []},
    text_map_propagators: [
      :trace_context,
      :baggage,
      Sentry.OpenTelemetry.Propagator
    ]
end
