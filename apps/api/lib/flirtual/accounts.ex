defmodule Flirtual.Accounts do
  @moduledoc """
  Users and their account settings as Ash resources: who may read and change each one, and
  which of its fields, is decided here.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain]

  alias Flirtual.Accounts.{EmailNotifications, Preferences, Privacy, PushNotifications, User}

  rest do
    routes do
      base_route "/users", User do
        get :read
        patch :update_email, route: "/:id/email", operation_id: "updateUserEmail"
        patch :update_password, route: "/:id/password", operation_id: "updateUserPassword"
        patch :deactivate, route: "/:id/deactivate"
        patch :reactivate, route: "/:id/reactivate"
      end

      base_route "/preferences", Preferences do
        get :read,
          route: "/:user_id",
          include: [:email_notifications, :push_notifications, :privacy]

        patch :update, route: "/:user_id"
        patch :dismiss, route: "/:user_id/dismiss"
      end

      base_route "/preferences", Privacy do
        get :read, route: "/:preferences_id/privacy"
        patch :update, route: "/:preferences_id/privacy"
      end

      base_route "/preferences", EmailNotifications do
        get :read, route: "/:preferences_id/email_notifications"
        patch :update, route: "/:preferences_id/email_notifications"
      end

      base_route "/preferences", PushNotifications do
        get :read, route: "/:preferences_id/push_notifications"
        patch :update, route: "/:preferences_id/push_notifications"
      end
    end
  end

  resources do
    resource User do
      define :get_user, action: :read, get_by: [:id]
      define :update_email, args: [:email]
      define :update_password, args: [:password, :password_confirmation]
      define :deactivate
      define :reactivate
      define :user_changed, action: :changed, args: [:user_id]
      define :user_active, action: :active, args: [:user_id]
    end

    resource Preferences do
      define :get_preferences, action: :read, get_by: [:user_id]
      define :update_preferences, action: :update
      define :dismiss, args: [:key]
    end

    resource Privacy do
      define :update_privacy, action: :update
    end

    resource EmailNotifications do
      define :update_email_notifications, action: :update
    end

    resource PushNotifications do
      define :update_push_notifications, action: :update
    end

    resource Flirtual.Accounts.ThirdPartySync
    resource Flirtual.Accounts.Passkey
  end
end
