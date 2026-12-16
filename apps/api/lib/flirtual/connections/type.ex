defmodule Flirtual.Connections.Type do
  @moduledoc """
  The services an account can be linked from. Never shrinks: connections to a provider that is
  turned off still load, and `Flirtual.Connections.Providers.enabled?/1` decides what can be
  linked.
  """
  use Ash.Type.Enum, values: [:google, :apple, :meta, :discord, :vrchat]
end
