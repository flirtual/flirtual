defmodule AshShortUUID do
  @constraints [
    ecto_type: [
      type: :atom,
      default: Ecto.ShortUUID,
      doc:
        "The `ecto_shortuuid` type that encodes and decodes the IDs: `Ecto.ShortUUID`, or one defined with `Ecto.ShortUUID.Builder` for another encoder."
    ]
  ]

  @moduledoc """
  An `Ash.Type` for UUIDs that are stored as UUIDs and exposed as ShortUUID strings.

  The data layer sees a `:uuid` column; resources, actions and APIs see the short ID.

      attribute :friend_id, AshShortUUID

  It wraps an [`ecto_shortuuid`](https://hexdocs.pm/ecto_shortuuid) type, as `Ash.Type.UUID`
  wraps `Ecto.UUID`: casting, loading and dumping are that type's, so an app that already
  uses one for its Ecto schemas gets the same IDs in Ash.

  ## Constraints

  #{Spark.Options.docs(@constraints)}

  To give a set of constraints a name, define an `Ash.Type.NewType`:

      defmodule MyApp.ShortUUID do
        use Ash.Type.NewType, subtype_of: AshShortUUID, constraints: [ecto_type: MyApp.EctoShortUUID]
      end

  ## Input

  Input may be the ShortUUID or the UUID it encodes, in hyphenated form; either way the value
  is the ShortUUID, so values compare with `==`. Anything else is an error, never an
  exception.

  ## Storage

  The data layer stores the 16-byte UUID. In embedded resources the value is kept as the
  hyphenated UUID, so it doesn't depend on the encoder.

  ## Other extensions

  `json_schema/1` is read by AshJsonApi and other OpenAPI generators, and `graphql_type/1`
  and `graphql_input_type/1` by AshGraphql, which then uses its `ID` scalar.
  """

  use Ash.Type

  @impl true
  def constraints, do: @constraints

  @impl true
  def init(constraints) do
    ecto_type = ecto_type(constraints)

    if Ecto.Type in behaviours(ecto_type) and ecto_type.type() == :uuid do
      {:ok, constraints}
    else
      {:error, "ecto_type must be an Ecto type stored as :uuid, got: #{inspect(ecto_type)}"}
    end
  end

  @impl true
  def storage_type(_constraints), do: :uuid

  @impl true
  def cast_input(nil, _constraints), do: {:ok, nil}

  def cast_input(value, constraints) do
    case ecto_type(constraints).cast(value) do
      {:ok, short_uuid} -> {:ok, short_uuid}
      _ -> {:error, message: "is not a valid ShortUUID or UUID"}
    end
  end

  @impl true
  def cast_stored(nil, _constraints), do: {:ok, nil}
  def cast_stored(value, constraints), do: ecto_type(constraints).load(value)

  @impl true
  def dump_to_native(nil, _constraints), do: {:ok, nil}
  def dump_to_native(value, constraints), do: ecto_type(constraints).dump(value)

  @impl true
  def dump_to_embedded(nil, _constraints), do: {:ok, nil}

  def dump_to_embedded(value, constraints) do
    with {:ok, binary_uuid} <- dump_to_native(value, constraints), do: Ecto.UUID.load(binary_uuid)
  end

  @impl true
  def cast_from_embedded(value, constraints), do: cast_input(value, constraints)

  @impl true
  def matches_type?(value, constraints),
    do: is_binary(value) and ecto_type(constraints).cast(value) == {:ok, value}

  @impl true
  def generator(constraints) do
    ecto_type = ecto_type(constraints)
    StreamData.repeatedly(fn -> ecto_type.generate() end)
  end

  @doc """
  The JSON Schema of the IDs: a string, with a generated ID as its example.

  Used by AshJsonApi and other OpenAPI generators. Returns a plain map with OpenAPI's keys.
  """
  @spec json_schema(Keyword.t()) :: map()
  def json_schema(constraints),
    do: %{type: :string, example: ecto_type(constraints).generate()}

  @doc "AshGraphql's type for the IDs: its `ID` scalar."
  @spec graphql_type(Keyword.t()) :: :id
  def graphql_type(_constraints), do: :id

  @doc "AshGraphql's input type for the IDs: its `ID` scalar."
  @spec graphql_input_type(Keyword.t()) :: :id
  def graphql_input_type(_constraints), do: :id

  defp ecto_type(constraints), do: Keyword.get(constraints, :ecto_type, Ecto.ShortUUID)

  # `init/1` runs while resources compile, so wait for the Ecto type to compile.
  defp behaviours(module) do
    if match?({:module, _}, Code.ensure_compiled(module)),
      do: module.module_info(:attributes) |> Keyword.get_values(:behaviour) |> List.flatten(),
      else: []
  end
end
