defmodule Flirtual.Connections.Connection.ProviderUrl do
  @moduledoc "A link the connection's provider builds: its avatar, or the profile on that site."
  use Ash.Resource.Calculation

  alias Flirtual.Connections.Providers

  @impl true
  def load(_query, _options, _context), do: [:type, :uid, :display_name, :avatar]

  @impl true
  def calculate(connections, options, _context) do
    Enum.map(connections, &apply(Providers.module!(&1.type), options[:function], [&1]))
  end
end
