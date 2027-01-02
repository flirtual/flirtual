# AshManticore

An [Ash](https://hexdocs.pm/ash) data layer for [Manticore Search](https://manticoresearch.com),
built the way [AshSqlite](https://hexdocs.pm/ash_sqlite) is: [AshSql](https://hexdocs.pm/ash_sql)
turns Ash queries into `Ecto.Query`s, and a small Ecto adapter renders them as SphinxQL over
[MyXQL](https://hexdocs.pm/myxql)'s connection. Filters, sorts and expression calculations come
from AshSql, as they do in AshPostgres.

Manticore speaks the MySQL protocol but not MySQL's SQL, so the adapter:

- sends every statement over the text protocol, with its values written in and escaped;
- writes upserts as `REPLACE`;
- ends each `SELECT` in a `LIMIT` and an `OPTION` clause, raising `max_matches` to cover the
  limit and offset;
- computes any expression a sort or filter needs in the select list under an alias, since
  SphinxQL's `ORDER BY` and `WHERE` take only columns and aliases.

## Installation

```elixir
def deps do
  [
    {:ash_manticore, "~> 0.1"}
  ]
end
```

It needs Elixir 1.17 and Ash 3.37 or later, and is tested against Manticore 32.

## Usage

A repo on the adapter, with MyXQL's options (Manticore's MySQL port is 9306):

```elixir
defmodule MyApp.SearchRepo do
  use Ecto.Repo, otp_app: :my_app, adapter: AshManticore.Adapter
end
```

```elixir
config :my_app, MyApp.SearchRepo,
  hostname: "localhost",
  port: 9306,
  username: "manticore"
```

Start the repo in your application's supervision tree. Set a username, even though Manticore
accepts any by default: MyXQL otherwise takes it from the `USER` environment variable, which a
container may not have.

A resource on the data layer:

```elixir
defmodule MyApp.Search.Profile do
  use Ash.Resource, domain: MyApp.Search, data_layer: AshManticore.DataLayer

  manticore do
    repo MyApp.SearchRepo
    table "profiles"
  end

  actions do
    defaults [:read, :destroy, create: :*]

    create :index do
      accept :*
      upsert? true
    end

    update :update do
      accept :*
      require_atomic? false
    end
  end

  attributes do
    integer_primary_key :id, writable?: true, generated?: false
    attribute :tags, {:array, :integer}, allow_nil?: false, default: []
    attribute :active_at, :integer, allow_nil?: false, default: 0
  end

  calculations do
    calculate :score, :float do
      argument :tag, :integer, allow_nil?: false
      argument :now, :integer, allow_nil?: false

      calculation expr(
                    if(has(tags, ^arg(:tag)), do: 2.0, else: 0.0) +
                      exp(type(active_at - ^arg(:now), :float) / 1_209_600.0) +
                      rand()
                  )
    end
  end
end
```

Both `manticore` options are required: `repo` is the `Ecto.Repo` above, and `table` is the
real-time table that holds the resource. Add `:ash_manticore` to `import_deps` in your
`.formatter.exs` to keep them free of parentheses.

Create its table with `AshManticore.DataLayer.create_table(MyApp.Search.Profile)`, then read
it sorted by the score:

```elixir
arguments = %{tag: 5, now: System.os_time(:second)}

MyApp.Search.Profile
|> Ash.Query.filter(intersects(tags, [1, 2, 3]))
|> Ash.Query.sort(score: {arguments, :desc})
|> Ash.Query.limit(50)
|> Ash.read!()
```

## What Manticore can and can't do here

- `id` is Manticore's document id: a positive integer that the resource sets.
- Every attribute holds a value; Manticore has no `NULL`. Give each attribute a default.
- `{:array, :integer}` attributes are `multi64` multi-value attributes. Filter them with
  `has/2` and `intersects/2`.
- `if/2`, `abs/1`, `exp/1`, `geodist/4` and `rand/0` work in filters, sorts and calculations.
  Arithmetic is typed as Ash types it, so wrap an integer column in `type(..., :float)` before
  mixing it with floats.
- A string is cut at its first NUL byte.
- An upsert replaces the whole document, so `upsert_fields` that keep stored values are
  refused.
- Update and destroy work one record at a time and aren't atomic: give update actions
  `require_atomic? false`.
- A read without a limit returns up to `max_matches` rows, 1000 unless the query sets it:
  `Ash.Query.set_context(query, %{data_layer: %{option: [max_matches: 5000]}})` sets any
  [`OPTION`](https://manual.manticoresearch.com/Searching/Options).
- No relationships, aggregates, transactions or full-text `MATCH()` yet.

## Tests

The tests run against a real Manticore:

```sh
docker run --rm -d -p 9306:9306 manticoresearch/manticore:32.1.3
mix test
```

`MANTICORE_HOST` and `MANTICORE_PORT` point them elsewhere.

## License

MIT; see [LICENSE](LICENSE).
