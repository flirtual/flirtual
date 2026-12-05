defmodule Flirtual.Accounts.ShortUUID do
  @moduledoc "Ids as the API sends them, in the encoding of `Flirtual.LegacyShortUUID`."
  use AshShortUUID, encoder: Flirtual.LegacyShortUUID
end
