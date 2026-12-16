defmodule Flirtual.Connections.Signals do
  @moduledoc "What happens to linked accounts that something else reacts to."
  use Ash.Signals

  signals do
    signal :connection_removed do
      description """
      A connection was unlinked or its user deleted. Carries its tokens as stored, still
      encrypted, so the provider can be asked to revoke the grant.
      """

      argument :type, Flirtual.Connections.Type, allow_nil?: false
      argument :encrypted_access_token, :string
      argument :encrypted_refresh_token, :string
    end
  end
end
