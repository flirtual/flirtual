defmodule Flirtual.Connections.Connection.ProviderUrl do
  @moduledoc "A link the connection's provider builds: its avatar, or the profile on that site."
  use Ash.Resource.Calculation

  @impl true
  def load(_query, _options, _context), do: [:type, :uid, :display_name, :avatar]

  @impl true
  def calculate(connections, options, _context) do
    Enum.map(connections, fn connection ->
      legacy =
        struct(Flirtual.Connection, Map.take(connection, [:type, :uid, :display_name, :avatar]))

      apply(Flirtual.Connection.provider!(connection.type), options[:function], [legacy])
    end)
  end
end
