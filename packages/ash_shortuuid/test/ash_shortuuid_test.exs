defmodule AshShortUUIDTest do
  use ExUnit.Case, async: true

  require Ash.Query
  alias AshShortUUID.Test.{Post, PrefixedID}

  # Pairs from ShortUUID 4.x's and ecto_shortuuid 1.0's documentation; `PrefixedID` puts `usr_`
  # in front of the same IDs.
  @pairs [
    {AshShortUUID, "550e8400-e29b-41d4-a716-446655440000", "550E8400E29B41D4A716446655440000",
     "H9cNmGXLEc8NWcZzSThA9S"},
    {AshShortUUID, "2a162ee5-02f4-4701-9e87-72762cbce5e2", "2A162EE502F447019E8772762CBCE5E2",
     "9VprZJ9U7Tgg2PJ8BfTAek"},
    {PrefixedID, "550e8400-e29b-41d4-a716-446655440000", "550E8400E29B41D4A716446655440000",
     "usr_H9cNmGXLEc8NWcZzSThA9S"}
  ]

  # Catches: a type that falls back to another encoder when called without constraints, as
  # `Ash.Type` callers may, or a stored form other than the 16 bytes a `uuid` column holds.
  test "a ShortUUID, its UUID and its stored bytes convert into one another" do
    for {type, uuid, hex, short_uuid} <- @pairs do
      bytes = Base.decode16!(hex)

      assert Ash.Type.cast_input(type, short_uuid, []) == {:ok, short_uuid}
      assert Ash.Type.cast_input(type, uuid, []) == {:ok, short_uuid}
      assert Ash.Type.dump_to_native(type, short_uuid, []) == {:ok, bytes}
      assert Ash.Type.cast_stored(type, bytes, []) == {:ok, short_uuid}
    end
  end

  # Catches: invalid input crashing the cast, or passed through as if it were an ID.
  test "invalid input is an error, not an exception" do
    for type <- [AshShortUUID, PrefixedID],
        value <- ["not a short uuid", "H9cNmGXLEc8NWcZzSThA9", <<0xFF, 0xFE>>, 123, :id] do
      assert {:error, _} = Ash.Type.cast_input(type, value, []),
             "#{inspect(value)} was accepted by #{inspect(type)}"
    end

    assert {:error, _} = Ash.Type.cast_input(PrefixedID, "H9cNmGXLEc8NWcZzSThA9S", [])
  end

  # Catches: an embedded value kept as raw bytes, which JSON can't hold.
  test "embedded values are kept as the hyphenated UUID" do
    uuid = "550e8400-e29b-41d4-a716-446655440000"

    assert Ash.Type.dump_to_embedded(PrefixedID, "usr_H9cNmGXLEc8NWcZzSThA9S", []) == {:ok, uuid}

    assert Ash.Type.cast_from_embedded(PrefixedID, uuid, []) ==
             {:ok, "usr_H9cNmGXLEc8NWcZzSThA9S"}
  end

  # Catches: generated IDs, or the schema's example, from another encoding than the type's, or
  # a random example, which changes every document built from the schema.
  test "generated IDs and the JSON Schema example are IDs the type accepts" do
    for type <- [AshShortUUID, PrefixedID] do
      ids = type |> Ash.Type.generator([]) |> Enum.take(20)
      %{type: :string, example: example} = type.json_schema([])
      assert type.json_schema([]) == %{type: :string, example: example}

      assert length(Enum.uniq(ids)) == 20

      for id <- [example | ids] do
        assert Ash.Type.cast_input(type, id, []) == {:ok, id}
      end
    end
  end

  # Catches: the primary key's UUID default left unencoded, or values not dumped and loaded.
  test "a resource writes, reads back and filters by its ShortUUIDs" do
    create! = &(Post |> Ash.Changeset.for_create(:create, &1) |> Ash.create!())
    post = create!.(%{user_id: "2a162ee5-02f4-4701-9e87-72762cbce5e2"})
    _other = create!.(%{user_id: "550e8400-e29b-41d4-a716-446655440000"})

    assert {:ok, _} = ShortUUID.decode(post.id)
    assert post.user_id == "usr_9VprZJ9U7Tgg2PJ8BfTAek"
    assert %Post{user_id: "usr_9VprZJ9U7Tgg2PJ8BfTAek"} = Ash.get!(Post, post.id)

    assert [%Post{id: id}] =
             Post |> Ash.Query.filter(user_id == "usr_9VprZJ9U7Tgg2PJ8BfTAek") |> Ash.read!()

    assert id == post.id
  end

  # Catches: an invalid ID crashing the action instead of failing validation.
  test "an invalid ID is a validation error" do
    assert {:error, %Ash.Error.Invalid{}} =
             Post |> Ash.Changeset.for_create(:create, %{user_id: "nope"}) |> Ash.create()
  end
end
