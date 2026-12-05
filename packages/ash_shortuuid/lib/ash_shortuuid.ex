defmodule AshShortUUID do
  @moduledoc """
  An `Ash.Type` for UUIDs that are stored as UUIDs and exposed as ShortUUID strings.

  The data layer sees a `:uuid` column; resources, actions and APIs see the short ID.

      attribute :friend_id, AshShortUUID

  ## Encoders

  `AshShortUUID` encodes with `ShortUUID`. For another encoder, such as another alphabet or a
  prefix, `use AshShortUUID` with any module implementing `ShortUUID.Behaviour`:

      defmodule MyApp.ShortUUID do
        use AshShortUUID, encoder: MyApp.Base58UUID
      end

  The encoder is part of the type, not a constraint, so every use of the type encodes the
  same way, including calls that pass no constraints. A module can be its own encoder
  (`encoder: __MODULE__`) by also implementing `ShortUUID.Behaviour`.

  The type relies on the behaviour's contract: `decode/1` accepts exactly the strings
  `encode/1` produces, and neither raises.

  ## Input

  Input may be the ShortUUID or the UUID it encodes, in any form the encoder's `encode/1`
  accepts; either way the value is the ShortUUID, so values compare with `==`. Anything else is
  an error, never an exception.

  ## Storage

  The data layer stores the 16-byte UUID. In embedded resources the value is kept as the
  hyphenated UUID, so it doesn't depend on the encoder.

  ## Other extensions

  `json_schema/1` is read by AshJsonApi and other OpenAPI generators, and `graphql_type/1`
  and `graphql_input_type/1` by AshGraphql, which then uses its `ID` scalar.
  """

  defmacro __using__(options) do
    options = Keyword.validate!(options, [:encoder])

    encoder =
      Keyword.get(options, :encoder) ||
        raise ArgumentError, "use AshShortUUID requires an :encoder, e.g. encoder: ShortUUID"

    quote do
      require AshShortUUID.Implementation
      AshShortUUID.Implementation.define(unquote(encoder))
    end
  end

  require AshShortUUID.Implementation
  AshShortUUID.Implementation.define(ShortUUID)
end
