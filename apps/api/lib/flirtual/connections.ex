defmodule Flirtual.Connections do
  @moduledoc """
  Accounts on other services linked to a user: linking them once the provider vouches for one,
  unlinking them, and who sees which. The OAuth redirects themselves are
  `FlirtualWeb.ConnectionController`'s.
  """
  use Ash.Domain,
    otp_app: :flirtual,
    backwards_compatible_interface?: false,
    extensions: [AshRest.Domain]

  rest do
    routes do
      base_route "/connections", Flirtual.Connections.Connection do
        delete :unlink, operation_id: "deleteConnection"
      end
    end
  end

  resources do
    resource Flirtual.Connections.Connection do
      define :link_connection, action: :link, args: [:type, :account]
      define :unlink_connection, action: :unlink
      define :remove_connection, action: :remove
    end
  end
end
