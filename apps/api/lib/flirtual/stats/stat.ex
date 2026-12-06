defmodule Flirtual.Stats.Stat do
  @moduledoc "A stat the analytics job measured, as its bucket holds it."
  use Ash.Resource,
    domain: Flirtual.Stats,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshRest.Resource]

  alias Flirtual.Stats.Bucket

  rest do
    type "stat"
  end

  actions do
    action :index, :map do
      description """
      Every stat, as the analytics job's `index.json` lists them: `updated_at`, and `stats`,
      each with how to chart it and the `name` (a template, with `dimensions`) to fetch it by.
      """

      run fn _input, _context -> Bucket.index() end
    end

    action :series, :map do
      description """
      A stat's values: a row for each date, positional under `columns`, dates as strings and
      the rest as numbers, or null where the job wrote none.
      """

      constraints fields: [
                    name: [type: :string, allow_nil?: false],
                    columns: [type: {:array, :string}, allow_nil?: false],
                    rows: [type: {:array, {:array, :term}}, allow_nil?: false]
                  ]

      argument :name, :string, allow_nil?: false

      run fn input, _context -> Bucket.series(input.arguments.name) end
    end
  end

  policies do
    policy always() do
      description "admins"
      authorize_if {Flirtual.Checks.ActorHasTag, tag: :admin}
    end
  end
end
