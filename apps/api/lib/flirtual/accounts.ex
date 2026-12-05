defmodule Flirtual.Accounts do
  @moduledoc """
  Users and their profiles as Ash resources over the tables the Ecto schemas own: who may read
  each one, and which of its fields, is decided here.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    extensions: [AshGraphql.Domain, AshJsonApi.Domain, AshRest.Domain]

  graphql do
    queries do
      get Flirtual.Accounts.User, :user, :read
      get Flirtual.Accounts.Profile, :profile, :by_user, identity: false
    end
  end

  json_api do
    routes do
      base_route "/users", Flirtual.Accounts.User do
        get :read
      end

      base_route "/profiles", Flirtual.Accounts.Profile do
        get :by_user, route: "/:user_id"
      end
    end
  end

  rest do
    routes do
      base_route "/users", Flirtual.Accounts.User do
        get :read
      end

      base_route "/profiles", Flirtual.Accounts.Profile do
        get :by_user, route: "/:user_id"
      end
    end
  end

  resources do
    resource Flirtual.Accounts.User do
      define :get_user, action: :read, get_by: [:id]
    end

    resource Flirtual.Accounts.Profile
    resource Flirtual.Accounts.Image
    resource Flirtual.Accounts.Prompt
    resource Flirtual.Accounts.ProfilePreferences
    resource Flirtual.Accounts.CustomWeights
    resource Flirtual.Accounts.AdvancedFilter
    resource Flirtual.Accounts.Preferences
    resource Flirtual.Accounts.Privacy
    resource Flirtual.Accounts.EmailNotifications
    resource Flirtual.Accounts.PushNotifications
    resource Flirtual.Accounts.Entitlement
    resource Flirtual.Accounts.Connection
    resource Flirtual.Accounts.Passkey
    resource Flirtual.Accounts.Block
    resource Flirtual.Accounts.LikesAndPasses
  end
end
