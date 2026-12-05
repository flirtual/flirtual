defmodule Flirtual.Accounts do
  @moduledoc """
  Users and their account settings as Ash resources: who may read each one, and which of its
  fields, is decided here.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain]

  rest do
    routes do
      base_route "/users", Flirtual.Accounts.User do
        get :read
      end
    end
  end

  resources do
    resource Flirtual.Accounts.User do
      define :get_user, action: :read, get_by: [:id]
      define :announce_user_changed, action: :announce_changed, args: [:user_id]
    end

    resource Flirtual.Accounts.Preferences
    resource Flirtual.Accounts.Privacy
    resource Flirtual.Accounts.EmailNotifications
    resource Flirtual.Accounts.PushNotifications
    resource Flirtual.Accounts.Passkey
  end
end
