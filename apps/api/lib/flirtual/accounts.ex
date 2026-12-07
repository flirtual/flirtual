defmodule Flirtual.Accounts do
  @moduledoc """
  Users and their account settings as Ash resources: who may read and change each one, and
  which of its fields, is decided here.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain, Ash.Policy.Authorizer]

  alias Flirtual.Accounts.{
    EmailNotifications,
    Passkey,
    Preferences,
    Privacy,
    PushNotifications,
    User
  }

  rest do
    routes do
      base_route "/auth", User do
        post :sign_up,
          route: "/sign-up",
          operation_id: "signUp",
          on_success: {FlirtualWeb.Authentication, :put_token, [:password]}

        put(:impersonate,
          route: "/session/impersonation",
          operation_id: "impersonateUser",
          on_success: {FlirtualWeb.Authentication, :switch_token, []}
        )

        post :redeem_magic_link,
          route: "/magic-link",
          operation_id: "redeemMagicLink",
          on_success: {FlirtualWeb.Authentication, :put_token, [:magic]}

        post :request_password_reset,
          route: "/password-reset",
          operation_id: "requestPasswordReset"

        post :reset_password_with_token,
          route: "/password-reset/confirm",
          operation_id: "resetPassword",
          on_success: {FlirtualWeb.Authentication, :put_token, [:password_reset]}

        post :send_email_confirmation,
          route: "/email-confirmation",
          operation_id: "sendEmailConfirmation"

        post :confirm_email_with_token,
          route: "/email-confirmation/confirm",
          operation_id: "confirmEmail",
          on_success: {FlirtualWeb.Authentication, :put_token, [:email_confirmation]}

        post :send_phone_code, route: "/phone", operation_id: "sendPhoneCode"

        post :sign_in_with_phone_code,
          route: "/phone/sign-in",
          operation_id: "signInWithPhone",
          on_success: {FlirtualWeb.Authentication, :put_token, [:phone]}

        post :sign_in_with_password,
          route: "/password",
          operation_id: "signInWithPassword",
          on_success: {FlirtualWeb.Authentication, :put_token, [:password]}

        post :sign_in_with_provider,
          route: "/provider",
          operation_id: "signInWithProvider",
          on_success: {FlirtualWeb.Authentication, :put_token, [:provider]}

        post :verify_sign_in,
          route: "/password/verify",
          operation_id: "verifySignIn",
          on_success: {FlirtualWeb.Authentication, :put_token, [:password]}

        post :resend_sign_in_code, route: "/password/resend", operation_id: "resendSignInCode"

        post :passkey_sign_in_options,
          route: "/passkey/options",
          operation_id: "passkeySignInOptions"

        post :sign_in_with_passkey,
          route: "/passkey",
          operation_id: "signInWithPasskey",
          on_success: {FlirtualWeb.Authentication, :put_token, [:passkey]}
      end

      base_route "/auth/session", Flirtual.Accounts.Session do
        get :current, route: "/", operation_id: "getSession"

        delete :sign_out,
          route: "/",
          operation_id: "signOut",
          on_success: {FlirtualWeb.Authentication, :drop_token, []}

        post :transfer, route: "/transfer", operation_id: "transferSession"

        delete :stop_impersonating,
          route: "/impersonation",
          operation_id: "stopImpersonating",
          on_success: {FlirtualWeb.Authentication, :switch_token, []}
      end

      base_route "/passkeys", Passkey do
        post :registration_options, route: "/options", operation_id: "passkeyRegistrationOptions"
        post :create, operation_id: "addPasskey"
        delete :destroy, operation_id: "removePasskey"
      end

      base_route "/users", User do
        get :by_reference, route: "/:id", operation_id: "getUser"
        get :by_slug, route: "/by-slug/:slug", operation_id: "getUserBySlug"
        get :feedback, route: "/by-slug/:slug/feedback", operation_id: "getFeedbackProfile"
        get :relationship, route: "/:id/relationship", operation_id: "getRelationship"

        patch :update, operation_id: "updateUser", read_action: :by_reference
        post :add_push_token, route: "/:id/push-tokens", read_action: :by_reference
        delete :reset_push_count, route: "/:id/notifications", read_action: :by_reference
        patch :update_rating_prompts, route: "/:id/rating-prompts", read_action: :by_reference
        patch :dismiss_news, route: "/:id/dismiss-news", read_action: :by_reference
        patch :update_email, route: "/:id/email", read_action: :by_reference
        patch :update_password, route: "/:id/password", read_action: :by_reference
        put(:deactivate, route: "/:id/deactivation", read_action: :by_reference)
        delete :reactivate, route: "/:id/deactivation", read_action: :by_reference
        delete :destroy, operation_id: "deleteUser", read_action: :by_reference
      end

      base_route "/preferences", Preferences do
        get :read,
          route: "/:user_id",
          include: [:email_notifications, :push_notifications, :privacy]

        patch :update, route: "/:user_id"
        patch :dismiss_notice, route: "/:user_id/dismiss-notice", operation_id: "dismissNotice"
      end

      base_route "/preferences", Privacy do
        get :read, route: "/:preferences_id/privacy"
        patch :update, route: "/:preferences_id/privacy"
      end

      base_route "/preferences", EmailNotifications do
        get :read, route: "/:preferences_id/email-notifications"
        patch :update, route: "/:preferences_id/email-notifications"
      end

      base_route "/preferences", PushNotifications do
        get :read, route: "/:preferences_id/push-notifications"
        patch :update, route: "/:preferences_id/push-notifications"
      end
    end
  end

  resources do
    resource User do
      define :get_user, action: :read, get_by: [:id]

      define :get_actor,
        action: :actor,
        args: [:id],
        default_options: [authorize?: false, not_found_error?: false]

      define :get_user_by_login,
        action: :by_login,
        args: [:login],
        default_options: [authorize?: false, not_found_error?: false]

      define :rehash_password, args: [:password], default_options: [authorize?: false]
      define :count_like, default_options: [authorize?: false]
      define :count_pass, default_options: [authorize?: false]
      define :count_push, default_options: [authorize?: false]

      define :recompute_status, default_options: [authorize?: false]
      define :record_discord_listing, args: [:listed], default_options: [authorize?: false]

      define :record_listmonk_subscriber,
        args: [:listmonk_id],
        default_options: [authorize?: false]

      define :remove_push_token,
        args: [:type, :token],
        default_options: [authorize?: false]

      define :update_email, args: [:email]
      define :update_password, args: [:password, :password_confirmation]
      define :add_news, args: [:news], default_options: [authorize?: false]
      define :deactivate_user, action: :deactivate
      define :reactivate_user, action: :reactivate
      define :user_changed, args: [:user_id]
      define :return_user, action: :return
    end

    resource Preferences do
      define :get_preferences, action: :read, get_by: [:user_id]
      define :update_preferences, action: :update
      define :dismiss_notice, args: [:key]
    end

    resource Privacy do
      define :update_privacy, action: :update
    end

    resource EmailNotifications do
      define :update_email_notifications, action: :update
      define :unsubscribe, args: [:token]
    end

    resource PushNotifications do
      define :update_push_notifications, action: :update
    end

    resource Flirtual.Accounts.ThirdPartySync

    resource Flirtual.Accounts.Login do
      define :record_login, action: :record
      define :verify_login, action: :verify, args: [:session_id]
      define :untrust_logins, action: :untrust
      define :get_login, action: :read, get_by: [:id], not_found_error?: false
      define :login_locations, action: :locations, args: [:user_id, :precision]
    end

    resource Flirtual.Accounts.Verification do
      define :issue_sign_in_code, action: :issue, args: [:login_id, {:optional, :leaked_password}]
      define :get_sign_in_code, action: :current, args: [:login_id]
    end

    resource Flirtual.Accounts.Passkey
    resource Flirtual.Accounts.Token
    resource Flirtual.Accounts.Session

    resource Flirtual.Accounts.LegacySession do
      define :get_legacy_session, action: :by_token, args: [:token], not_found_error?: false
    end
  end

  policies do
    # A banned user still reads their session and themselves, to be shown the ban, and may
    # delete their account.
    policy always() do
      authorize_if {Flirtual.Checks.ActorNotBanned,
                    allow_banned: [
                      {Flirtual.Accounts.Session, :current},
                      {User, :read},
                      {User, :by_reference},
                      {User, :destroy}
                    ]}
    end
  end
end
