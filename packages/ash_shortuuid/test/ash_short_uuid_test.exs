defmodule AshShortUUIDTest do
  use ExUnit.Case, async: true

  require Ash.Query
  alias AshShortUUID.Test.{Post, PrefixedID}

  # Pairs from ShortUUID 4.x's and ecto_shortuuid 1.0's documentation; `PrefixedID` puts `usr_`
  # in front of the same IDs.
  @pairs [
    {Ecto.ShortUUID, "550e8400-e29b-41d4-a716-446655440000", "550E8400E29B41D4A716446655440000",
     "H9cNmGXLEc8NWcZzSThA9S"},
    {Ecto.ShortUUID, "2a162ee5-02f4-4701-9e87-72762cbce5e2", "2A162EE502F447019E8772762CBCE5E2",
     "9VprZJ9U7Tgg2PJ8BfTAek"},
    {PrefixedID, "550e8400-e29b-41d4-a716-446655440000", "550E8400E29B41D4A716446655440000",
     "usr_H9cNmGXLEc8NWcZzSThA9S"}
  ]

  # Catches: the ecto_type constraint ignored, or the stored form not the 16 bytes a `uuid`
  # column holds.
  test "a ShortUUID, its UUID and its stored bytes convert into one another" do
    for {ecto_type, uuid, hex, short_uuid} <- @pairs do
      constraints = [ecto_type: ecto_type]
      bytes = Base.decode16!(hex)

      assert AshShortUUID.cast_input(short_uuid, constraints) == {:ok, short_uuid}
      assert AshShortUUID.cast_input(uuid, constraints) == {:ok, short_uuid}
      assert AshShortUUID.dump_to_native(short_uuid, constraints) == {:ok, bytes}
      assert AshShortUUID.cast_stored(bytes, constraints) == {:ok, short_uuid}
    end
  end

  # Catches: invalid input crashing the cast, or passed through as if it were an ID.
  test "invalid input is an error, not an exception" do
    for ecto_type <- [Ecto.ShortUUID, PrefixedID],
        value <- ["", "not a short uuid", "H9cNmGXLEc8NWcZzSThA9", <<0xFF, 0xFE>>, 123, :id] do
      assert {:error, _} = AshShortUUID.cast_input(value, ecto_type: ecto_type),
             "#{inspect(value)} was accepted with #{inspect(ecto_type)}"
    end
  end

  # Catches: a module that isn't a uuid-stored Ecto type accepted, failing only on first use.
  test "the ecto_type constraint must be an Ecto type stored as a uuid" do
    assert {:ok, _} = Ash.Type.init(AshShortUUID, ecto_type: PrefixedID)
    assert {:error, _} = Ash.Type.init(AshShortUUID, ecto_type: String)
    assert {:error, _} = Ash.Type.init(AshShortUUID, ecto_type: Ecto.Enum)
  end

  # Catches: an embedded value kept as raw bytes, which JSON can't hold.
  test "embedded values are kept as the hyphenated UUID" do
    constraints = [ecto_type: PrefixedID]
    uuid = "550e8400-e29b-41d4-a716-446655440000"

    assert AshShortUUID.dump_to_embedded("usr_H9cNmGXLEc8NWcZzSThA9S", constraints) ==
             {:ok, uuid}

    assert AshShortUUID.cast_from_embedded(uuid, constraints) ==
             {:ok, "usr_H9cNmGXLEc8NWcZzSThA9S"}
  end

  # Catches: generated IDs, or the schema's example, from another encoding than the type's.
  test "generated IDs and the JSON Schema example are IDs the type accepts" do
    for ecto_type <- [Ecto.ShortUUID, PrefixedID] do
      constraints = [ecto_type: ecto_type]
      ids = constraints |> AshShortUUID.generator() |> Enum.take(20)
      %{type: :string, example: example} = AshShortUUID.json_schema(constraints)

      assert length(Enum.uniq(ids)) == 20

      for id <- [example | ids] do
        assert AshShortUUID.cast_input(id, constraints) == {:ok, id}
      end
    end
  end

  # Catches: the primary key's UUID default left unencoded, or values not dumped and loaded.
  test "a resource writes, reads back and filters by its ShortUUIDs" do
    create! = &(Post |> Ash.Changeset.for_create(:create, &1) |> Ash.create!())
    post = create!.(%{user_id: "2a162ee5-02f4-4701-9e87-72762cbce5e2"})
    _other = create!.(%{user_id: "550e8400-e29b-41d4-a716-446655440000"})

    assert {:ok, _} = Ecto.ShortUUID.cast(post.id)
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
