defmodule AshShortUUID.Implementation do
  @moduledoc false
  # The callbacks of `AshShortUUID` and every type defined with `use AshShortUUID`. Each type
  # gets small clauses that pass its encoder to the functions below, so the logic isn't
  # copied into every type module.

  defmacro define(encoder) do
    quote do
      use Ash.Type

      @impl Ash.Type
      def storage_type(_constraints), do: :uuid

      @impl Ash.Type
      def cast_input(nil, _constraints), do: {:ok, nil}

      def cast_input(value, _constraints),
        do: AshShortUUID.Implementation.cast(unquote(encoder), value)

      @impl Ash.Type
      def cast_stored(nil, _constraints), do: {:ok, nil}

      def cast_stored(value, _constraints),
        do: AshShortUUID.Implementation.load(unquote(encoder), value)

      @impl Ash.Type
      def dump_to_native(nil, _constraints), do: {:ok, nil}

      def dump_to_native(value, _constraints),
        do: AshShortUUID.Implementation.dump(unquote(encoder), value)

      @impl Ash.Type
      def dump_to_embedded(nil, _constraints), do: {:ok, nil}

      def dump_to_embedded(value, _constraints) do
        with {:ok, bytes} <- AshShortUUID.Implementation.dump(unquote(encoder), value),
             do: Ecto.UUID.load(bytes)
      end

      @impl Ash.Type
      def cast_from_embedded(value, constraints), do: cast_input(value, constraints)

      @impl Ash.Type
      def matches_type?(value, _constraints),
        do: AshShortUUID.Implementation.cast(unquote(encoder), value) == {:ok, value}

      @impl Ash.Type
      def generator(_constraints),
        do:
          StreamData.repeatedly(fn -> AshShortUUID.Implementation.generate(unquote(encoder)) end)

      @doc """
      The JSON Schema of the IDs: a string, with a generated ID as its example.

      Used by AshJsonApi and other OpenAPI generators. Returns a plain map with OpenAPI's keys.
      """
      @spec json_schema(Keyword.t()) :: map()
      # The example is a fixed UUID (RFC 9562's DNS namespace) encoded, so the document a
      # schema goes into is the same every time it's built.
      def json_schema(_constraints),
        do: %{
          type: :string,
          example: unquote(encoder).encode!("6ba7b810-9dad-11d1-80b4-00c04fd430c8")
        }

      @doc "AshGraphql's type for the IDs: its `ID` scalar."
      @spec graphql_type(Keyword.t()) :: :id
      def graphql_type(_constraints), do: :id

      @doc "AshGraphql's input type for the IDs: its `ID` scalar."
      @spec graphql_input_type(Keyword.t()) :: :id
      def graphql_input_type(_constraints), do: :id
    end
  end

  @invalid {:error, message: "is not a valid ShortUUID or UUID"}

  def cast(encoder, value) when is_binary(value) do
    case encoder.decode(value) do
      {:ok, _uuid} ->
        {:ok, value}

      {:error, _} ->
        case encoder.encode(value) do
          {:ok, short_uuid} -> {:ok, short_uuid}
          {:error, _} -> @invalid
        end
    end
  end

  def cast(_encoder, _value), do: @invalid

  def load(encoder, bytes) do
    with {:ok, uuid} <- Ecto.UUID.load(bytes), do: encoder.encode(uuid)
  end

  def dump(encoder, short_uuid) do
    with {:ok, uuid} <- encoder.decode(short_uuid), do: Ecto.UUID.dump(uuid)
  end

  def generate(encoder), do: encoder.encode!(Ecto.UUID.generate())
end
