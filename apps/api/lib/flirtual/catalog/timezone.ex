defmodule Flirtual.Catalog.Timezone do
  @moduledoc "A timezone someone can pick, with its offset from UTC now."
  use Ash.Resource,
    domain: Flirtual.Catalog,
    data_layer: Ash.DataLayer.Simple,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  actions do
    read :read do
      primary? true
      description "Every timezone, by offset, then city."

      prepare fn query, _context ->
        Ash.DataLayer.Simple.set_data(
          query,
          Enum.map(Flirtual.Timezones.with_offsets(), &struct(__MODULE__, &1))
        )
      end
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if always()
    end
  end

  attributes do
    attribute :id, :string,
      primary_key?: true,
      allow_nil?: false,
      public?: true,
      description: "The IANA timezone id."

    attribute :offset, :integer,
      allow_nil?: false,
      public?: true,
      description: "Seconds ahead of UTC, now."

    attribute :aliases, {:array, :string},
      allow_nil?: false,
      default: [],
      public?: true,
      description: "Older ids a browser may report for it."
  end
end
