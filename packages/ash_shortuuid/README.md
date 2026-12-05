# AshShortUUID

An [Ash](https://hexdocs.pm/ash) type for IDs that are stored as UUIDs and exposed as
[ShortUUID](https://hexdocs.pm/shortuuid) strings: the data layer keeps a `uuid` column, and
resources, actions and APIs see `H9cNmGXLEc8NWcZzSThA9S` instead of
`550e8400-e29b-41d4-a716-446655440000`.

It wraps an [`ecto_shortuuid`](https://hexdocs.pm/ecto_shortuuid) type, the way `Ash.Type.UUID`
wraps `Ecto.UUID`, so Ash and your Ecto schemas share one definition of your IDs.

## Installation

```elixir
def deps do
  [
    {:ash_shortuuid, "~> 0.1"}
  ]
end
```

## Usage

Use `AshShortUUID` like any other attribute type:

```elixir
attributes do
  uuid_primary_key :id, type: AshShortUUID
  attribute :friend_id, AshShortUUID, public?: true
end
```

Input may be the ShortUUID or the UUID it encodes, in hyphenated form; either way the value is
the ShortUUID. Anything else fails to cast with an "is not a valid ShortUUID or UUID" error.
In filters, pass the ShortUUID: Ash doesn't cast equality filter values, so a UUID only matches
where the data layer converts it (`Ash.DataLayer.Ets`, for one, doesn't).

The primary key defaults to a random UUID, which the type encodes; pass
`default: &Ash.UUIDv7.generate/0` for time-ordered ones. Foreign keys aren't derived from it:
give `belongs_to` the type with `attribute_type: AshShortUUID`.

### Encodings

The `ecto_type` constraint takes the `ecto_shortuuid` type that encodes the IDs. It defaults to
`Ecto.ShortUUID`; for another encoder, such as another alphabet or a prefix, define a type with
`Ecto.ShortUUID.Builder` and name the pair with an `Ash.Type.NewType`:

```elixir
defmodule MyApp.EctoShortUUID do
  use Ecto.ShortUUID.Builder, encoder: MyApp.Base58UUID
end

defmodule MyApp.ShortUUID do
  use Ash.Type.NewType, subtype_of: AshShortUUID, constraints: [ecto_type: MyApp.EctoShortUUID]
end
```

IDs encoded with shortuuid before 3.0 are the reverse of the ones it gives today, and most of
them decode to a different, valid UUID under the current encoding rather than failing. If your
IDs came from shortuuid 2.x (directly, or through `ecto_shortuuid` before 1.0), give
`Ecto.ShortUUID.Builder` an encoder that reverses the string around `ShortUUID` in both
directions.

### Other extensions

- AshJsonApi and other OpenAPI generators read `json_schema/1`: a string, with a generated ID
  as its example.
- AshGraphql reads `graphql_type/1` and `graphql_input_type/1`: its `ID` scalar.

Neither is a dependency.

## License

MIT; see [LICENSE](LICENSE).
