defmodule Flirtual.Accounts.ShortUUID do
  @moduledoc "Ids as the API sends them, in the encoding of `Flirtual.LegacyShortUUID`."
  use Ash.Type.NewType,
    subtype_of: AshShortUUID,
    constraints: [ecto_type: Flirtual.LegacyShortUUID]
end
