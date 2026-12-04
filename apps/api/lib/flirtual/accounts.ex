defmodule Flirtual.Accounts do
  use Ash.Domain,
    otp_app: :flirtual,
    extensions: [AshJsonApi.Domain]

  json_api do
    routes do
      base_route "/users", Flirtual.Accounts.User do
        get :read
      end

      base_route "/profiles", Flirtual.Accounts.Profile do
        get :read, route: "/:user_id"
      end
    end
  end

  resources do
    resource Flirtual.Accounts.User do
      define :get_user, action: :read, get_by: [:id]
    end

    resource Flirtual.Accounts.Profile
    resource Flirtual.Accounts.Preferences
    resource Flirtual.Accounts.Privacy
    resource Flirtual.Accounts.Block
    resource Flirtual.Accounts.LikesAndPasses
  end
end
