defmodule FlirtualWeb.GraphqlSchema do
  @moduledoc "The GraphQL schema AshGraphql builds from the `Flirtual.Accounts` resources."
  use Absinthe.Schema

  use AshGraphql, domains: [Flirtual.Accounts]

  import_types Absinthe.Plug.Types

  # A `packages/data` entry, sent as its id.
  scalar :data_entry, description: "The id of an entry in `packages/data`." do
    serialize(fn %{id: id} -> id end)
    parse(fn _ -> :error end)
  end

  query do
  end
end
