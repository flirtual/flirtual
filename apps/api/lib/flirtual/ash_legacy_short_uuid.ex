defmodule Flirtual.AshLegacyShortUUID do
  @moduledoc "The Ash type for Flirtual's IDs, in the encoding of `Flirtual.LegacyShortUUID`."
  use AshShortUUID, encoder: Flirtual.LegacyShortUUID
end
