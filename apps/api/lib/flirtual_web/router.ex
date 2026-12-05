defmodule FlirtualWeb.Router do
  use FlirtualWeb, :router

  import Phoenix.Router
  import Plug.Conn

  import Phoenix.LiveDashboard.Router
  import Oban.Web.Router

  import FlirtualWeb.ErrorHelpers
  import FlirtualWeb.SessionController

  pipeline :api do
    plug(:accepts, ["json"])
  end

  def require_authenticated_user(conn, _opts) do
    case conn.assigns[:session] do
      nil ->
        conn |> put_error(:unauthorized, :invalid_credentials) |> halt()

      %{user: %Flirtual.User{banned_at: banned_at}} when not is_nil(banned_at) ->
        conn |> put_error(:forbidden, :account_banned) |> halt()

      _ ->
        conn
    end
  end

  def allow_banned_user(conn, _opts) do
    if conn.assigns[:session] do
      conn
    else
      conn |> put_error(:unauthorized, :invalid_credentials) |> halt()
    end
  end

  def fetch_authorization_token(conn, _) do
    with authorization_header when is_list(authorization_header) <-
           get_req_header(conn, "authorization"),
         authorization_value when is_binary(authorization_value) <-
           List.first(authorization_header),
         [token_type, token] <- String.split(authorization_value, " ") do
      conn
      |> assign(:authorization_token_type, token_type)
      |> assign(:authorization_token, token)
    else
      _ ->
        conn
        |> put_error(:unauthorized, :invalid_credentials)
        |> halt()
    end
  end

  def require_valid_user(conn, _opts) do
    user = conn.assigns[:session].user

    if user.deactivated_at !== nil do
      conn
      |> put_error(:forbidden, :account_deactivated)
      |> halt()
    else
      conn
    end
  end

  def require_acknowledged_user(conn, _opts) do
    if conn.assigns[:session].user.moderator_message do
      conn
      |> put_error(:forbidden, :warning_unacknowledged)
      |> halt()
    else
      conn
    end
  end

  def require_debugger_user(conn, _opts) do
    user = conn.assigns[:session] && conn.assigns[:session].user

    if user && :debugger in user.tags do
      conn
    else
      conn |> put_error(:not_found) |> halt()
    end
  end

  def put_dashboard_csp(conn, _opts) do
    nonce = 16 |> :crypto.strong_rand_bytes() |> Base.encode64()

    conn
    |> assign(:csp_nonce, nonce)
    |> put_resp_header(
      "content-security-policy",
      "default-src 'self'; img-src 'self' data:; " <>
        "script-src 'nonce-#{nonce}'; style-src 'nonce-#{nonce}'; " <>
        "style-src-attr 'unsafe-inline'; " <>
        "base-uri 'self'; form-action 'self'; frame-ancestors 'none'"
    )
  end

  pipeline :debugger_dashboard do
    plug(:accepts, ["html"])
    plug(:fetch_session)
    plug(:protect_from_forgery)

    plug(:put_secure_browser_headers, %{
      "content-security-policy" => "default-src 'none'; frame-ancestors 'none'"
    })

    plug(:put_dashboard_csp)
    plug(:fetch_current_session)
    plug(:require_debugger_user)
  end

  # The image pipeline's services sign in with the image access token as a bearer token, and
  # act as `Flirtual.Media.Pipeline`; everyone else needs a session.
  def put_ash_actor(conn, _opts) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token] ->
        case Flirtual.Media.Pipeline.authenticate(token) do
          {:ok, actor} ->
            Ash.PlugHelpers.set_actor(conn, actor)

          :error ->
            put_rest_error(conn, %AshRest.Error{
              status: 401,
              code: "invalid_access_token",
              message: "The access token is invalid"
            })
        end

      _ ->
        conn = conn |> fetch_session() |> fetch_current_session([]) |> require_rest_user([])
        if conn.halted, do: conn, else: put_session_actor(conn)
    end
  end

  # Actions read the session they came from as `session` in their context.
  defp put_session_actor(%{assigns: %{session: session}} = conn) do
    conn
    |> Ash.PlugHelpers.set_actor(session.user)
    |> Ash.PlugHelpers.update_context(&Map.put(&1 || %{}, :session, session))
  end

  # The Ash domains' REST routes answer in AshRest's error shape. A banned user may only appeal
  # their ban or verify their age; `account_banned` tells the app to show the ban.
  @banned_operations [
    {"POST", ["appeals"]},
    {"GET", ["age-verifications", "current"]},
    {"POST", ["age-verifications"]}
  ]

  def require_rest_user(conn, _opts) do
    case conn.assigns[:session] do
      nil ->
        put_rest_error(conn, %AshRest.Error{
          status: 401,
          code: "invalid_credentials",
          message: "Sign in first"
        })

      %{user: %Flirtual.User{banned_at: banned_at}} when not is_nil(banned_at) ->
        ["api", "rest" | path] = conn.path_info

        if {conn.method, path} in @banned_operations,
          do: conn,
          else: put_rest_error(conn, Flirtual.Moderation.Errors.AccountBanned.exception([]))

      _ ->
        conn
    end
  end

  defp put_rest_error(conn, error) do
    {status, body} = AshRest.Error.response(error)
    conn |> put_status(status) |> Phoenix.Controller.json(body) |> halt()
  end

  # Where the request comes from, for actions that record it.
  def put_ash_context(conn, _opts) do
    region = FlirtualWeb.Utilities.get_conn_region(conn)
    Ash.PlugHelpers.update_context(conn, &Map.put(&1 || %{}, :region, region))
  end

  scope "/api/rest" do
    pipe_through([:api, :put_ash_actor, :put_ash_context])

    forward("/swaggerui", OpenApiSpex.Plug.SwaggerUI,
      path: "/api/rest/open_api",
      default_model_expand_depth: 4
    )

    forward("/", FlirtualWeb.RestRouter)
  end

  scope "/" do
    pipe_through(:debugger_dashboard)

    live_dashboard("/dashboard",
      metrics: FlirtualWeb.Telemetry,
      csp_nonce_assign_key: :csp_nonce,
      on_mount: [{FlirtualWeb.LiveDashboardAuth, :require_debugger}]
    )

    oban_dashboard("/oban",
      csp_nonce_assign_key: :csp_nonce,
      on_mount: [{FlirtualWeb.LiveDashboardAuth, :require_debugger}]
    )
  end

  # Yoti's notifications that an age check changed, to the URL each session was opened with.
  scope "/v1/age-verification" do
    forward("/notification", AshHooks.Plug,
      resource: Flirtual.Moderation.AgeVerification.Receipt,
      source: :yoti
    )
  end

  scope "/", FlirtualWeb do
    pipe_through(:api)

    scope "/v1" do
      get("/config", ConfigController, :get)

      get("/timezones", DataController, :timezones)

      scope "/support/articles" do
        get("/", SupportController, :list_articles)
        get("/:article_id", SupportController, :get_article)
      end

      for module <- Flirtual.Data.modules(),
          function_exported?(Code.ensure_loaded!(module), :endpoint, 0) do
        get("/#{module.file()}", DataController, :list, assigns: %{data: module})
      end

      scope "/users" do
        get("/count", UsersController, :count)

        scope "/:user_id" do
          get("/preview", UsersController, :preview)
        end
      end

      scope "/images" do
        get("/files/*path", ImageController, :local_file)

        scope "/uploads" do
          options("/", ImageController, :tus_options)
          post("/", ImageController, :tus_create)

          scope "/:image_id" do
            options("/", ImageController, :tus_options)
            get("/", ImageController, :tus_head)
            patch("/", ImageController, :tus_patch)
          end
        end

        scope "/:image_id" do
          get("/view", ImageController, :view)
        end
      end

      scope "/feedback" do
        pipe_through(:fetch_authorization_token)

        scope "/:slug" do
          get("/", FeedbackController, :feedback_profile)
        end
      end

      scope "/vrchat" do
        pipe_through(:fetch_authorization_token)

        scope "/instances" do
          post("/random", VRChatController, :create_random_instance)
        end
      end

      scope "/chargebee" do
        pipe_through(:fetch_authorization_token)

        post("/", ChargebeeController, :webhook)
      end

      scope "/revenuecat" do
        pipe_through(:fetch_authorization_token)

        post("/", RevenueCatController, :webhook)
      end

      scope "/unsubscribe" do
        get("/", UnsubscribeController, :get)
        post("/", UnsubscribeController, :post)
      end

      get("/health", HealthController, :health)
    end

    scope "/" do
      pipe_through([:fetch_session, :fetch_current_session])

      scope "/v1/" do
        scope "/session" do
          post("/", SessionController, :login)
          post("/phone", PhoneLoginController, :send_code)
          post("/phone/verify", PhoneLoginController, :verify)

          scope "/transfer" do
            get("/:token", SessionTransferController, :consume)

            scope "/" do
              pipe_through(:require_authenticated_user)

              post("/", SessionTransferController, :create)
            end
          end

          scope "/" do
            pipe_through(:allow_banned_user)

            get("/", SessionController, :get)
            delete("/", SessionController, :delete)
          end
        end

        post("/support/tickets", SupportController, :create_ticket)

        scope "/auth" do
          post("/magic", SessionController, :magic_login)

          scope "/email/confirm" do
            post("/", UsersController, :confirm_email)

            scope "/" do
              pipe_through(:require_authenticated_user)

              delete("/", UsersController, :resend_confirm_email)
            end
          end

          scope "/password" do
            delete("/", UsersController, :reset_password)

            scope "/reset" do
              post("/", UsersController, :confirm_reset_password)
            end
          end

          scope "/passkey" do
            get("/authentication-challenge", PasskeyController, :get_authentication_challenge)
            post("/authenticate", PasskeyController, :authenticate)

            scope "/" do
              pipe_through(:require_authenticated_user)

              get("/registration-challenge", PasskeyController, :get_registration_challenge)
              post("/", PasskeyController, :create)
              delete("/", PasskeyController, :delete)
            end
          end

          scope "/sudo" do
            scope "/" do
              pipe_through(:require_authenticated_user)

              post("/", SessionController, :sudo)
            end

            scope "/" do
              pipe_through(:allow_banned_user)

              delete("/", SessionController, :revoke_sudo)
            end
          end

          scope "/verification" do
            post("/", SessionController, :verify)
            post("/resend", SessionController, :resend_verification)
          end
        end

        scope "/translate" do
          pipe_through([:require_authenticated_user])

          post("/", LLMController, :translate)
        end

        scope "/vrchat" do
          pipe_through([:require_authenticated_user])

          get("/worlds/search", VRChatController, :search_worlds)
          get("/worlds/:category", VRChatController, :get_worlds_by_category)

          # post("/instances", VRChatController, :create_instance)
        end

        scope "/connections" do
          get("/authorize", ConnectionController, :authorize)
          get("/grant", ConnectionController, :grant)
          post("/grant", ConnectionController, :grant)
          get("/meta/callback", ConnectionController, :meta_callback)
          get("/meta/callback/app", ConnectionController, :meta_callback_app)
        end

        scope "/plans" do
          get("/", SubscriptionController, :list_plans)
        end

        scope "/subscriptions" do
          pipe_through(:require_authenticated_user)

          get("/checkout", SubscriptionController, :checkout)
          get("/manage", SubscriptionController, :manage)
          post("/reconcile", SubscriptionController, :reconcile)
        end

        scope "/stats" do
          pipe_through([:require_authenticated_user, :require_valid_user])

          get("/", StatsController, :index)

          scope "/:stat_name" do
            get("/", StatsController, :get)
            get("/download", StatsController, :download)
          end
        end

        scope "/conversations" do
          pipe_through([:require_authenticated_user, :require_valid_user])

          get("/", ConversationController, :list)
          delete("/unread", ConversationController, :mark_read)
          post("/observe", ConversationController, :observe)

          scope "/:conversation_id" do
            get("/", ConversationController, :get)
            delete("/", ConversationController, :leave)
            delete("/unread", ConversationController, :mark_conversation_read)
            get("/messages", ConversationController, :list_messages)

            scope "/" do
              pipe_through(:require_acknowledged_user)
              post("/messages", ConversationController, :send_message)
            end
          end
        end

        scope "/queue" do
          pipe_through([:require_authenticated_user, :require_valid_user])
          get("/", MatchmakingController, :queue_information)
          get("/inspect", MatchmakingController, :inspect_query)
          delete("/notice", MatchmakingController, :dismiss_notice)

          scope "/" do
            pipe_through(:require_acknowledged_user)

            post("/", MatchmakingController, :response)
            delete("/", MatchmakingController, :undo_response)
            delete("/prospect", MatchmakingController, :skip_prospect)
          end
        end

        scope "/matches" do
          pipe_through([:require_authenticated_user, :require_valid_user])
          delete("/", MatchmakingController, :unmatch)
        end

        scope "/likes" do
          pipe_through([:require_authenticated_user, :require_valid_user])

          get("/", MatchmakingController, :list_likes)
          get("/preview", MatchmakingController, :preview_likes)
          delete("/", MatchmakingController, :reset_likes)
        end

        scope "/passes" do
          pipe_through([:require_authenticated_user, :require_valid_user])
          delete("/", MatchmakingController, :reset_passes)
        end

        scope "/users" do
          post("/", UsersController, :create)

          scope "/" do
            pipe_through(:require_authenticated_user)

            delete("/", UsersController, :delete)
          end

          scope "/:slug/name" do
            pipe_through([:require_authenticated_user, :require_valid_user])

            get("/", UsersController, :get)
          end

          scope "/:user_id" do
            pipe_through(:require_authenticated_user)

            get("/", UsersController, :get)
            get("/relationship", UsersController, :get_relationship)
            post("/", UsersController, :update)

            delete("/", UsersController, :admin_delete)

            get("/inspect", UsersController, :inspect)

            post("/block", UsersController, :block)
            delete("/block", UsersController, :unblock)

            post("/promotional-premium", UsersController, :grant_promotional)
            delete("/promotional-premium", UsersController, :revoke_promotional)

            post("/push-token", UsersController, :add_push_token)
            delete("/push-count", UsersController, :reset_push_count)
            post("/rating-prompts", UsersController, :update_rating_prompts)
            delete("/news", UsersController, :remove_news)
          end
        end
      end
    end
  end

  if Mix.env() == :dev do
    pipeline :browser do
      plug(:accepts, ["html"])
      plug(:fetch_session)
      plug(:protect_from_forgery)

      plug(:put_secure_browser_headers, %{
        "content-security-policy" =>
          "default-src 'self'; frame-ancestors 'none'; img-src * data:; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'"
      })
    end

    scope "/dev" do
      pipe_through(:browser)

      forward("/mailbox", Plug.Swoosh.MailboxPreview)
      get("/login/:user_id", FlirtualWeb.SessionController, :dev_login)
    end
  end
end
