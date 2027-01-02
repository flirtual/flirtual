# AshShortUUID

An [Ash](https://hexdocs.pm/ash) type for IDs that are stored as UUIDs and exposed as
[ShortUUID](https://hexdocs.pm/shortuuid) strings: the data layer keeps a `uuid` column, and
resources, actions and APIs see `H9cNmGXLEc8NWcZzSThA9S` instead of
`550e8400-e29b-41d4-a716-446655440000`.

## Installation

```elixir
def deps do
  [
    {:ash_shortuuid, "~> 0.1"}
  ]
end
```

It needs Elixir 1.17 and Ash 3.25 or later.

## Usage

Use `AshShortUUID` like any other attribute type:

```elixir
attributes do
  uuid_primary_key :id, type: AshShortUUID
  attribute :friend_id, AshShortUUID, public?: true
end
```

Input may be the ShortUUID or the UUID it encodes; either way the value is the ShortUUID.
Anything else fails to cast with an "is not a valid ShortUUID or UUID" error.
In filters, pass the ShortUUID: Ash doesn't cast equality filter values, so a UUID only matches
where the data layer converts it (`Ash.DataLayer.Ets`, for one, doesn't).

The primary key defaults to a random UUID, which the type encodes; pass
`default: &Ash.UUIDv7.generate/0` for time-ordered ones. Foreign keys aren't derived from it:
give `belongs_to` the type with `attribute_type: AshShortUUID`.

### Encodings

`AshShortUUID` encodes with `ShortUUID`. For another encoder, such as another alphabet or a
prefix, define a type with `use AshShortUUID` and any module implementing
`ShortUUID.Behaviour`, such as one built with `ShortUUID.Builder`:

```elixir
defmodule MyApp.Base58UUID do
  use ShortUUID.Builder, alphabet: :base58
end

defmodule MyApp.ShortUUID do
  use AshShortUUID, encoder: MyApp.Base58UUID
end
```

The encoder is part of the type rather than a constraint, so the type encodes the same way
wherever it is used, including calls that pass no constraints. A module can be its own
encoder: implement `ShortUUID.Behaviour` in it and pass `encoder: __MODULE__`.

IDs encoded with shortuuid before 3.0 are the reverse of the ones it gives today, and most of
them decode to a different, valid UUID under the current encoding rather than failing. If your
IDs came from shortuuid 2.x, give the type an encoder that reverses the string around
`ShortUUID` in both directions.

### Other extensions

- AshJsonApi and other OpenAPI generators read `json_schema/1`: a string, with a generated ID
  as its example.
- AshGraphql reads `graphql_type/1` and `graphql_input_type/1`: its `ID` scalar.

Neither is a dependency.

## License

MIT; see [LICENSE](LICENSE).
