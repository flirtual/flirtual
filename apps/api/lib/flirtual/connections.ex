defmodule Flirtual.Connections do
  @moduledoc """
  Accounts on other services linked to a user: linking them once the provider vouches for one,
  unlinking them, and who sees which. The OAuth redirects themselves are
  `FlirtualWeb.ConnectionController`'s.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain, Ash.Policy.Authorizer]

  rest do
    routes do
      base_route "/users/:user_id/connections", Flirtual.Connections.Connection do
        put(:link_with_token, route: "/:type", operation_id: "linkConnectionWithToken")
        delete :unlink, route: "/:type", operation_id: "unlinkConnection", read_action: :for_user
      end

      base_route "/vrchat-worlds", Flirtual.Connections.VRChatWorld do
        index :search, route: "/search", operation_id: "searchVRChatWorlds"
        index :by_category, route: "/:category", operation_id: "listVRChatWorlds"
      end
    end
  end

  resources do
    resource Flirtual.Connections.Connection do
      define :link_connection, action: :link, args: [:type, :account]
      define :unlink_connection, action: :unlink
    end

    resource Flirtual.Connections.VRChatWorld
  end

  policies do
    policy always() do
      authorize_if Flirtual.Checks.ActorNotBanned
    end
  end
end
