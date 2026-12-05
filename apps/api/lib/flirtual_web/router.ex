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

  pipeline :graphql do
    plug(AshGraphql.Plug)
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

  def require_verifiable_user(conn, _opts) do
    case conn.assigns[:session] do
      nil ->
        conn |> put_error(:unauthorized, :invalid_credentials) |> halt()

      %{user: %Flirtual.User{} = user} ->
        if is_nil(user.banned_at) or Flirtual.AgeVerification.required?(user),
          do: conn,
          else: conn |> put_error(:forbidden, :account_banned) |> halt()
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

  def put_ash_actor(conn, _opts),
    do: Ash.PlugHelpers.set_actor(conn, conn.assigns[:session].user)

  scope "/gql" do
    # No `accepts`: GraphiQL is a page, and Absinthe answers in JSON either way.
    pipe_through([
      :fetch_session,
      :fetch_current_session,
      :require_authenticated_user,
      :put_ash_actor,
      :graphql
    ])

    if Mix.env() == :dev do
      forward "/playground", Absinthe.Plug.GraphiQL,
        schema: Module.concat(["FlirtualWeb.GraphqlSchema"]),
        interface: :playground
    end

    forward "/", Absinthe.Plug, schema: Module.concat(["FlirtualWeb.GraphqlSchema"])
  end

  scope "/api/rest" do
    pipe_through([
      :api,
      :fetch_session,
      :fetch_current_session,
      :require_authenticated_user,
      :put_ash_actor
    ])

    forward "/swaggerui", OpenApiSpex.Plug.SwaggerUI,
      path: "/api/rest/open_api",
      default_model_expand_depth: 4

    forward "/", FlirtualWeb.RestRouter
  end

  scope "/api/json" do
    pipe_through([
      :api,
      :fetch_session,
      :fetch_current_session,
      :require_authenticated_user,
      :put_ash_actor
    ])

    get "/open_api", FlirtualWeb.OpenApi, []

    forward "/swaggerui", OpenApiSpex.Plug.SwaggerUI,
      path: "/api/json/open_api",
      default_model_expand_depth: 4

    forward "/", FlirtualWeb.AshJsonApiRouter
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
        scope "/variants" do
          pipe_through(:fetch_authorization_token)

          post("/", ImageController, :update_variants)
        end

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

      scope "/age-verification" do
        post("/notification", AgeVerificationController, :notification)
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

        scope "/appeals" do
          pipe_through(:allow_banned_user)

          post("/", AppealController, :create)
        end

        post("/support/tickets", SupportController, :create_ticket)

        scope "/age-verification" do
          pipe_through(:require_verifiable_user)

          get("/", AgeVerificationController, :get)
          post("/", AgeVerificationController, :create)
        end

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

          scope "/" do
            pipe_through(:require_authenticated_user)

            get("/available", ConnectionController, :list_available)
            delete("/", ConnectionController, :delete)
          end
        end

        scope "/plans" do
          get("/", SubscriptionController, :list_plans)
        end

        scope "/images" do
          pipe_through(:require_authenticated_user)

          post("/", ImageController, :upload)
          post("/search", ImageController, :search)

          scope "/:image_id" do
            get("/", ImageController, :get)
            get("/similar", ImageController, :similar)

            delete("/", ImageController, :delete)
            delete("/illegal", ImageController, :delete_illegal)
          end
        end

        scope "/worlds" do
          pipe_through([:require_authenticated_user, :require_valid_user])

          scope "/:world_id" do
            get("/profiles", ProfileController, :list_by_world)
          end
        end

        scope "/subscriptions" do
          pipe_through(:require_authenticated_user)

          get("/checkout", SubscriptionController, :checkout)
          get("/manage", SubscriptionController, :manage)
          post("/reconcile", SubscriptionController, :reconcile)
        end

        scope "/reports" do
          pipe_through([:require_authenticated_user, :require_valid_user])

          get("/", ReportController, :list)
          post("/", ReportController, :create)
          delete("/", ReportController, :delete)

          scope "/:report_id" do
            get("/", ReportController, :get)
            delete("/", ReportController, :delete)
          end
        end

        scope "/moderation-events" do
          pipe_through([:require_authenticated_user, :require_valid_user])

          get("/", ModerationEventController, :list)
          post("/:event_id/review", ModerationEventController, :review)
        end

        scope "/stats" do
          pipe_through([:require_authenticated_user, :require_valid_user])

          get("/", StatsController, :index)

          scope "/:stat_name" do
            get("/", StatsController, :get)
            get("/download", StatsController, :download)
          end
        end

        scope "/flags" do
          pipe_through([:require_authenticated_user, :require_valid_user])

          get("/", FlagController, :search)
          post("/", FlagController, :create)

          scope "/:flag_id" do
            delete("/", FlagController, :delete)
          end
        end

        scope "/conversations" do
          pipe_through([:require_authenticated_user, :require_valid_user])

          get("/", ConversationController, :list)
          get("/token", ConversationController, :token)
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

          scope "/" do
            pipe_through([:require_authenticated_user, :require_valid_user])

            get("/", UsersController, :search)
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
            get("/moderation-events", UsersController, :list_moderation_events)

            post("/deactivate", UsersController, :deactivate)
            delete("/deactivate", UsersController, :reactivate)

            post("/block", UsersController, :block)
            delete("/block", UsersController, :unblock)

            post("/suspend", UsersController, :suspend)
            delete("/suspend", UsersController, :unsuspend)

            post("/indef-shadowban", UsersController, :indef_shadowban)
            delete("/indef-shadowban", UsersController, :unindef_shadowban)

            post("/payments-ban", UsersController, :payments_ban)
            delete("/payments-ban", UsersController, :payments_unban)

            post("/promotional-premium", UsersController, :grant_promotional)
            delete("/promotional-premium", UsersController, :revoke_promotional)

            scope "/warn" do
              post("/", UsersController, :warn)
              delete("/", UsersController, :revoke_warn)
              put("/", UsersController, :acknowledge_warn)
            end

            scope "/note" do
              post("/", UsersController, :add_note)
              delete("/", UsersController, :remove_note)
            end

            scope "/tags" do
              post("/", UsersController, :add_tag)
              delete("/", UsersController, :remove_tag)
            end

            scope "/email" do
              post("/", UsersController, :update_email)
            end

            post("/password", UsersController, :update_password)

            post("/age-range", UsersController, :age_range)
            post("/push-token", UsersController, :add_push_token)
            delete("/push-count", UsersController, :reset_push_count)
            post("/rating-prompts", UsersController, :update_rating_prompts)
            delete("/news", UsersController, :remove_news)

            scope "/preferences" do
              post("/", UsersController, :update_preferences)
              post("/privacy", UsersController, :update_privacy_preferences)
              post("/notifications", UsersController, :update_notifications_preferences)
            end

            scope "/profile" do
              post("/", ProfileController, :update)

              scope "/personality" do
                get("/", ProfileController, :get_personality)
                post("/", ProfileController, :update_personality)
              end

              post("/colors", ProfileController, :update_colors)

              scope "/images" do
                post("/", ProfileController, :update_images)
                put("/", ProfileController, :create_images)
              end

              post("/prompts", ProfileController, :update_prompts)
              post("/preferences", ProfileController, :update_preferences)
              post("/custom-weights", ProfileController, :update_custom_weights)
              post("/advanced-filters", ProfileController, :update_advanced_filters)
              post("/geolocation", ProfileController, :update_geolocation)
              delete("/geolocation", ProfileController, :delete_geolocation)
            end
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
