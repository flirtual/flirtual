defmodule Flirtual.Connections do
  @moduledoc "Accounts on other services linked to a user, as Ash resources."
  use Ash.Domain, otp_app: :flirtual, backwards_compatible_interface?: false

  resources do
    resource Flirtual.Connections.Connection
  end
end
