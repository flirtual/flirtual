defmodule Flirtual.LegacyShortUUIDTest do
  use ExUnit.Case, async: true

  alias Flirtual.LegacyShortUUID

  # From shortuuid 2.1.2's docs, and a production `legacy_id` in packages/data.
  @ids [
    {"2a162ee5-02f4-4701-9e87-72762cbce5e2", "keATfB8JP2ggT7U9JZrpV9"},
    {"ef034aaa-03ed-4954-bc88-c42043b7ffc0", "jBVZ29YcQ2dDXbURb6AxXk"}
  ]

  test "encodes and decodes IDs as shortuuid 2.x did, as an Ash type too" do
    for {uuid, short_uuid} <- @ids do
      binary = Ecto.UUID.dump!(uuid)

      assert LegacyShortUUID.encode!(uuid) == short_uuid
      assert LegacyShortUUID.decode!(short_uuid) == uuid
      assert Ash.Type.cast_stored(LegacyShortUUID, binary) == {:ok, short_uuid}
      assert Ash.Type.cast_input(LegacyShortUUID, uuid) == {:ok, short_uuid}
      assert Ash.Type.cast_input(LegacyShortUUID, short_uuid) == {:ok, short_uuid}
      assert Ash.Type.dump_to_native(LegacyShortUUID, short_uuid) == {:ok, binary}
    end
  end
end
